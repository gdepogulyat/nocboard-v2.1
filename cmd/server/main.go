package main

import (
	"crypto/rand"
	"crypto/sha256"
	"embed"
	"encoding/hex"
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"io/fs"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"sync"
	"time"

	"github.com/kardianos/service"
)

//go:embed all:web
var webFS embed.FS

type DiskSmart struct {
	Label string  `json:"label"`
	Free  float64 `json:"free"`
	Life  float64 `json:"life"`
	IsSys bool    `json:"is_sys"`
}

type Telemetry struct {
	CPU      float64            `json:"cpu"`
	RAM      float64            `json:"ram"`
	Temp     *float64           `json:"temp"`
	Disks    map[string]float64 `json:"disks"`
	DiskLife *float64           `json:"disk_life"`
	Smart    []DiskSmart        `json:"smart"`
}

type Host struct {
	ID        string     `json:"id"`
	IP        string     `json:"ip"`
	Name      string     `json:"name"`
	Org       string     `json:"org"`
	Port      int        `json:"port"`
	Page      int        `json:"page"`
	Online    bool       `json:"online"`
	LastError string     `json:"last_error"`
	Telemetry *Telemetry `json:"telemetry"`
}

type Page struct {
	ID   int    `json:"id"`
	Name string `json:"name"`
}

type Th struct {
	W float64 `json:"w"`
	C float64 `json:"c"`
}

type Alerts struct {
	CPU      Th `json:"cpu"`
	RAM      Th `json:"ram"`
	DiskFree Th `json:"diskFree"`
	Temp     Th `json:"temp"`
	Life     Th `json:"life"`
}

type ServerConfig struct {
	ListenPort int      `json:"listen_port"`
	Language   string   `json:"language"`
	Salt       string   `json:"salt"`
	PassHash   string   `json:"pass_hash"`
	Pages      []Page   `json:"pages"`
	Alerts     Alerts   `json:"alerts"`
	Hosts      []Host   `json:"hosts"`
}

var (
	cfg     ServerConfig
	mu      sync.RWMutex
	path    string
	logPath string
	sess    = map[string]bool{}
	sessM   sync.Mutex
)

func initLog() {
	exe, _ := os.Executable()
	logPath = filepath.Join(filepath.Dir(exe), "server_error.log")
}

func logError(msg string, err error) {
	f, e := os.OpenFile(logPath, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0644)
	if e != nil {
		return
	}
	f.WriteString(fmt.Sprintf("%s: %s - %v\n", time.Now().Format(time.RFC3339), msg, err))
	f.Close()
}

func defAlerts() Alerts {
	return Alerts{
		CPU:      Th{W: 90, C: 0},
		RAM:      Th{W: 90, C: 0},
		DiskFree: Th{W: 5, C: 0},
		Temp:     Th{W: 0, C: 85},
		Life:     Th{W: 0, C: 10},
	}
}

func newSalt() string {
	b := make([]byte, 16)
	rand.Read(b)
	return hex.EncodeToString(b)
}

func hashPass(salt, pass string) string {
	h := sha256.Sum256([]byte(salt + pass))
	return hex.EncodeToString(h[:])
}

func cfgPath() string {
	exe, _ := os.Executable()
	return filepath.Join(filepath.Dir(exe), "server_config.json")
}

func loadConfig() {
	path = cfgPath()
	b, err := os.ReadFile(path)
	if err != nil {
		salt := newSalt()
		cfg = ServerConfig{
			ListenPort: 9100,
			Language:   "en",
			Salt:       salt,
			PassHash:   hashPass(salt, "admin"),
			Pages:      []Page{{ID: 1, Name: "Main"}},
			Alerts:     defAlerts(),
			Hosts:      []Host{},
		}
		saveConfig()
		return
	}
	json.Unmarshal(b, &cfg)
	if cfg.ListenPort == 0 {
		cfg.ListenPort = 9100
	}
	if cfg.Language == "" {
		cfg.Language = "en"
	}
	if len(cfg.Pages) == 0 {
		cfg.Pages = []Page{{ID: 1, Name: "Main"}}
	}
	if cfg.Alerts.CPU.W == 0 && cfg.Alerts.CPU.C == 0 {
		cfg.Alerts = defAlerts()
	}
	for i := range cfg.Hosts {
		if cfg.Hosts[i].Page == 0 {
			cfg.Hosts[i].Page = 1
		}
	}
}

func saveConfig() {
	b, _ := json.MarshalIndent(cfg, "", "  ")
	os.WriteFile(path, b, 0600)
}

func auth(r *http.Request) bool {
	c, err := r.Cookie("nb_session")
	if err != nil {
		return false
	}
	sessM.Lock()
	defer sessM.Unlock()
	return sess[c.Value]
}

func requireAuth(h func(http.ResponseWriter, *http.Request)) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if !auth(r) {
			http.Error(w, "unauthorized", 401)
			return
		}
		h(w, r)
	}
}

func poll() {
	defer func() {
		if r := recover(); r != nil {
			logError("poll panic", fmt.Errorf("%v", r))
		}
	}()
	for {
		mu.RLock()
		hostsCopy := make([]Host, len(cfg.Hosts))
		copy(hostsCopy, cfg.Hosts)
		mu.RUnlock()

		results := make([]Host, len(hostsCopy))
		copy(results, hostsCopy)
		for i := range hostsCopy {
			h := &results[i]
			url := fmt.Sprintf("http://%s:%d/metrics", h.IP, h.Port)
			cl := &http.Client{Timeout: 8 * time.Second}
			resp, err := cl.Get(url)
			if err != nil {
				h.Online = false
				h.LastError = err.Error()
				logError("poll request "+url, err)
				continue
			}
			body, _ := io.ReadAll(resp.Body)
			resp.Body.Close()
			var t Telemetry
			if err := json.Unmarshal(body, &t); err != nil {
				h.Online = false
				h.LastError = "bad JSON"
				continue
			}
			h.Online = true
			h.LastError = ""
			h.Telemetry = &t
		}
		mu.Lock()
		for i := range results {
			for j := range cfg.Hosts {
				if cfg.Hosts[j].ID == results[i].ID {
					cfg.Hosts[j].Online = results[i].Online
					cfg.Hosts[j].LastError = results[i].LastError
					cfg.Hosts[j].Telemetry = results[i].Telemetry
					break
				}
			}
		}
		mu.Unlock()
		time.Sleep(10 * time.Second)
	}
}

func localSubnets() []string {
	var nets []string
	ifaces, _ := net.Interfaces()
	for _, ifc := range ifaces {
		if ifc.Flags&net.FlagUp == 0 || ifc.Flags&net.FlagLoopback != 0 {
			continue
		}
		addrs, _ := ifc.Addrs()
		for _, a := range addrs {
			ipn, ok := a.(*net.IPNet)
			if !ok {
				continue
			}
			ip4 := ipn.IP.To4()
			if ip4 == nil {
				continue
			}
			ones, _ := ipn.Mask.Size()
			if ones != 24 {
				continue
			}
			base := fmt.Sprintf("%d.%d.%d", ip4[0], ip4[1], ip4[2])
			nets = append(nets, base)
		}
	}
	return nets
}

type srvProg struct{}

func (p *srvProg) Start(s service.Service) error {
	go poll()
	go run()
	return nil
}

func (p *srvProg) Stop(s service.Service) error { return nil }

func run() {
	defer func() {
		if r := recover(); r != nil {
			logError("run panic", fmt.Errorf("%v", r))
		}
	}()
	mux := http.NewServeMux()
	mux.HandleFunc("/api/config", func(w http.ResponseWriter, r *http.Request) {
		mu.RLock()
		l := cfg.Language
		mu.RUnlock()
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(map[string]string{"language": l})
	})
	mux.HandleFunc("/api/login", func(w http.ResponseWriter, r *http.Request) {
		var in struct{ Password string }
		json.NewDecoder(r.Body).Decode(&in)
		mu.RLock()
		ok := hashPass(cfg.Salt, in.Password) == cfg.PassHash
		mu.RUnlock()
		if !ok {
			http.Error(w, "bad", 401)
			return
		}
		tok := make([]byte, 32)
		rand.Read(tok)
		s := hex.EncodeToString(tok)
		sessM.Lock()
		sess[s] = true
		sessM.Unlock()
		http.SetCookie(w, &http.Cookie{Name: "nb_session", Value: s, HttpOnly: true, Path: "/", MaxAge: 30 * 24 * 3600})
		w.WriteHeader(200)
	})
	mux.HandleFunc("/api/state", requireAuth(func(w http.ResponseWriter, r *http.Request) {
		mu.RLock()
		out := cfg.Hosts
		mu.RUnlock()
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(out)
	}))
	mux.HandleFunc("/api/pages", func(w http.ResponseWriter, r *http.Request) {
		if !auth(r) {
			http.Error(w, "unauthorized", 401)
			return
		}
		switch r.Method {
		case "GET":
			mu.RLock()
			out := cfg.Pages
			mu.RUnlock()
			w.Header().Set("Content-Type", "application/json")
			json.NewEncoder(w).Encode(out)
		case "POST":
			var in struct{ Name string }
			json.NewDecoder(r.Body).Decode(&in)
			mu.Lock()
			max := 0
			for _, p := range cfg.Pages {
				if p.ID > max {
					max = p.ID
				}
			}
			cfg.Pages = append(cfg.Pages, Page{ID: max + 1, Name: in.Name})
			saveConfig()
			mu.Unlock()
			w.WriteHeader(200)
		case "PUT":
			var in Page
			json.NewDecoder(r.Body).Decode(&in)
			mu.Lock()
			for i := range cfg.Pages {
				if cfg.Pages[i].ID == in.ID {
					cfg.Pages[i].Name = in.Name
				}
			}
			saveConfig()
			mu.Unlock()
			w.WriteHeader(200)
		case "DELETE":
			id := r.URL.Query().Get("id")
			var pid int
			fmt.Sscanf(id, "%d", &pid)
			mu.Lock()
			if len(cfg.Pages) > 1 {
				np := cfg.Pages[:0]
				for _, p := range cfg.Pages {
					if p.ID != pid {
						np = append(np, p)
					}
				}
				cfg.Pages = np
				for i := range cfg.Hosts {
					if cfg.Hosts[i].Page == pid {
						cfg.Hosts[i].Page = cfg.Pages[0].ID
					}
				}
				saveConfig()
			}
			mu.Unlock()
			w.WriteHeader(200)
		}
	})
	mux.HandleFunc("/api/alerts", func(w http.ResponseWriter, r *http.Request) {
		if !auth(r) {
			http.Error(w, "unauthorized", 401)
			return
		}
		if r.Method == "GET" {
			mu.RLock()
			out := cfg.Alerts
			mu.RUnlock()
			w.Header().Set("Content-Type", "application/json")
			json.NewEncoder(w).Encode(out)
			return
		}
		var in Alerts
		json.NewDecoder(r.Body).Decode(&in)
		mu.Lock()
		cfg.Alerts = in
		saveConfig()
		mu.Unlock()
		w.WriteHeader(200)
	})
	mux.HandleFunc("/api/hosts", func(w http.ResponseWriter, r *http.Request) {
		if !auth(r) {
			http.Error(w, "unauthorized", 401)
			return
		}
		switch r.Method {
		case "POST":
			var in Host
			json.NewDecoder(r.Body).Decode(&in)
			in.ID = fmt.Sprintf("h%d", time.Now().UnixNano())
			if in.Port == 0 {
				in.Port = 9105
			}
			if in.Page == 0 {
				in.Page = 1
			}
			mu.Lock()
			cfg.Hosts = append(cfg.Hosts, in)
			saveConfig()
			mu.Unlock()
			w.WriteHeader(200)
		case "PUT":
			var in Host
			json.NewDecoder(r.Body).Decode(&in)
			mu.Lock()
			for i := range cfg.Hosts {
				if cfg.Hosts[i].ID == in.ID {
					cfg.Hosts[i].IP = in.IP
					cfg.Hosts[i].Name = in.Name
					cfg.Hosts[i].Org = in.Org
					cfg.Hosts[i].Port = in.Port
					cfg.Hosts[i].Page = in.Page
				}
			}
			saveConfig()
			mu.Unlock()
			w.WriteHeader(200)
		case "DELETE":
			id := r.URL.Query().Get("id")
			mu.Lock()
			nh := cfg.Hosts[:0]
			for _, h := range cfg.Hosts {
				if h.ID != id {
					nh = append(nh, h)
				}
			}
			cfg.Hosts = nh
			saveConfig()
			mu.Unlock()
			w.WriteHeader(200)
		}
	})
	mux.HandleFunc("/api/scan", requireAuth(func(w http.ResponseWriter, r *http.Request) {
		port := r.URL.Query().Get("port")
		if port == "" {
			port = "9105"
		}
		found := []Host{}
		var wg sync.WaitGroup
		ch := make(chan Host, 256)
		for _, base := range localSubnets() {
			for i := 1; i <= 254; i++ {
				ip := fmt.Sprintf("%s.%d", base, i)
				wg.Add(1)
				go func(ip string) {
					defer wg.Done()
					url := fmt.Sprintf("http://%s:%s/metrics", ip, port)
					cl := &http.Client{Timeout: 600 * time.Millisecond}
					resp, err := cl.Get(url)
					if err != nil {
						return
					}
					body, _ := io.ReadAll(resp.Body)
					resp.Body.Close()
					var t Telemetry
					if json.Unmarshal(body, &t) != nil {
						return
					}
					ch <- Host{IP: ip, Port: 9105, Name: ip}
				}(ip)
			}
		}
		wg.Wait()
		close(ch)
		for h := range ch {
			found = append(found, h)
		}
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(found)
	}))
	mux.HandleFunc("/api/password", requireAuth(func(w http.ResponseWriter, r *http.Request) {
		var in struct{ Old, New string }
		json.NewDecoder(r.Body).Decode(&in)
		mu.Lock()
		if hashPass(cfg.Salt, in.Old) != cfg.PassHash {
			mu.Unlock()
			http.Error(w, "bad", 401)
			return
		}
		cfg.Salt = newSalt()
		cfg.PassHash = hashPass(cfg.Salt, in.New)
		saveConfig()
		mu.Unlock()
		w.WriteHeader(200)
	}))
	sub, _ := fs.Sub(webFS, "web")
	mux.Handle("/", http.FileServer(http.FS(sub)))
	addr := fmt.Sprintf(":%d", cfg.ListenPort)
	http.ListenAndServe(addr, mux)
}

func main() {
	initLog()
	loadConfig()
	prg := &srvProg{}
	svcConfig := &service.Config{
		Name:        "NocBoardServer",
		DisplayName: "NocBoard Server",
		Description: "NocBoard monitoring server",
	}
	s, _ := service.New(prg, svcConfig)
	fs := flag.NewFlagSet(os.Args[0], flag.ExitOnError)
	port := fs.Int("port", 9100, "Web panel port")
	pass := fs.String("pass", "admin", "Admin password")
	lang := fs.String("lang", "en", "Default UI language (en/ru)")
	if len(os.Args) > 1 {
		switch os.Args[1] {
		case "install":
			fs.Parse(os.Args[2:])
			mu.Lock()
			cfg.ListenPort = *port
			cfg.Language = *lang
			cfg.Salt = newSalt()
			cfg.PassHash = hashPass(cfg.Salt, *pass)
			saveConfig()
			mu.Unlock()
			s.Install()
			return
		case "uninstall":
			s.Uninstall()
			return
		case "stop":
			s.Stop()
			return
		case "start":
			s.Start()
			return
		}
	}
	if !service.Interactive() {
		s.Run()
		return
	}
	go poll()
	run()
}