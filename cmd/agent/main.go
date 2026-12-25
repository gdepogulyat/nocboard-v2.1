package main

import (
	"embed"
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"time"

	"github.com/kardianos/service"
	"github.com/shirou/gopsutil/v3/cpu"
	"github.com/shirou/gopsutil/v3/disk"
	"github.com/shirou/gopsutil/v3/mem"
)

//go:embed assets/*
var assetsFS embed.FS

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

type AgentConfig struct {
	ListenPort int    `json:"listen_port"`
	ServerIP   string `json:"server_ip"`
}

var (
	cfg       AgentConfig
	cfgPath   string
	binDir    string
	sensorMu  sync.Mutex
	sensorOut []byte
	sensorErr error
)

func main() {
	binDir = filepath.Dir(os.Args[0])
	cfgPath = filepath.Join(binDir, "agent_config.json")
	loadConfig()

	prg := &agentProg{}
	svcConfig := &service.Config{
		Name:        "NocBoardAgent",
		DisplayName: "NocBoard Agent",
		Description: "NocBoard hardware metrics agent",
	}
	s, _ := service.New(prg, svcConfig)

	fs := flag.NewFlagSet(os.Args[0], flag.ExitOnError)
	serverIP := fs.String("server", "", "Restrict access to this server IP (optional)")
	port := fs.Int("port", 9105, "Agent listen port")

	if len(os.Args) > 1 {
		switch os.Args[1] {
		case "install":
			fs.Parse(os.Args[2:])
			cfg.ServerIP = *serverIP
			cfg.ListenPort = *port
			saveConfig()
			extractAssets()
			openFirewallPort(cfg.ListenPort)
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

	go startSensorLoop()
	startHTTPServer(cfg.ListenPort)
}

type agentProg struct{}

func (p *agentProg) Start(s service.Service) error {
	go startSensorLoop()
	go startHTTPServer(cfg.ListenPort)
	return nil
}

func (p *agentProg) Stop(s service.Service) error { return nil }

func loadConfig() {
	b, err := os.ReadFile(cfgPath)
	if err != nil {
		cfg = AgentConfig{ListenPort: 9105}
		saveConfig()
		return
	}
	json.Unmarshal(b, &cfg)
	if cfg.ListenPort == 0 {
		cfg.ListenPort = 9105
	}
}

func saveConfig() {
	b, _ := json.MarshalIndent(cfg, "", "  ")
	os.WriteFile(cfgPath, b, 0600)
}

func extractAssets() {
	entries, err := assetsFS.ReadDir("assets")
	if err != nil {
		return
	}
	for _, e := range entries {
		if e.IsDir() {
			continue
		}
		data, err := assetsFS.ReadFile("assets/" + e.Name())
		if err != nil {
			continue
		}
		outPath := filepath.Join(binDir, e.Name())
		os.WriteFile(outPath, data, 0755)
	}
}

func openFirewallPort(port int) {
	if runtime.GOOS == "windows" {
		exec.Command("netsh", "advfirewall", "firewall", "delete", "rule",
			"name=NocBoard Agent").Run()
		exec.Command("netsh", "advfirewall", "firewall", "add", "rule",
			"name=NocBoard Agent", "dir=in", "action=allow", "protocol=TCP",
			fmt.Sprintf("localport=%d", port)).Run()
	} else {
		exec.Command("ufw", "allow", fmt.Sprintf("%d/tcp", port)).Run()
	}
}

func runScript(mode, arg string) ([]byte, error) {
	var cmdPath string
	var args []string
	if runtime.GOOS == "windows" {
		cmdPath = "C:\\Windows\\Sysnative\\WindowsPowerShell\\v1.0\\powershell.exe"
		if _, err := os.Stat(cmdPath); err != nil {
			cmdPath = "powershell.exe"
		}
		scriptPath := filepath.Join(binDir, "get_hw.ps1")
		args = []string{"-NoProfile", "-ExecutionPolicy", "Bypass", "-File", scriptPath, mode}
		if arg != "" {
			args = append(args, arg)
		}
	} else {
		cmdPath = "/bin/bash"
		scriptPath := filepath.Join(binDir, "get_hw.sh")
		args = []string{scriptPath, mode}
		if arg != "" {
			args = append(args, arg)
		}
	}
	cmd := exec.Command(cmdPath, args...)
	cmd.Env = append(os.Environ(), "PATH="+os.Getenv("PATH"))
	return cmd.Output()
}

func collectTemp() *float64 {
	out, err := runScript("temp", "")
	if err != nil {
		return nil
	}
	var v float64
	fmt.Sscanf(strings.TrimSpace(string(out)), "%f", &v)
	if v <= 0 {
		return nil
	}
	return &v
}

func collectSmart() []DiskSmart {
	out, err := runScript("discovery", "")
	if err != nil {
		return nil
	}
	var disc struct {
		Data []struct {
			Label string `json:"{#DISKLABEL}"`
			Idx   string `json:"{#DISKIDX}"`
			IsSys bool   `json:"{#DISKISSYS}"`
		} `json:"data"`
	}
	if err := json.Unmarshal(out, &disc); err != nil {
		return nil
	}

	var smart []DiskSmart
	for _, d := range disc.Data {
		lifeOut, err := runScript("disk", d.Idx)
		if err != nil {
			continue
		}
		var life float64
		fmt.Sscanf(strings.TrimSpace(string(lifeOut)), "%f", &life)

		var free float64
		if d.IsSys {
			var usagePath string
			if runtime.GOOS == "windows" {
				usagePath = "C:"
			} else {
				usagePath = "/"
			}
			if u, err := disk.Usage(usagePath); err == nil {
				free = 100 - u.UsedPercent
			}
		}

		smart = append(smart, DiskSmart{
			Label: d.Label,
			Free:  free,
			Life:  life,
			IsSys: d.IsSys,
		})
	}
	return smart
}

func collectLegacyDisk() (map[string]float64, *float64) {
	disks := map[string]float64{}
	var life *float64
	partitions, _ := disk.Partitions(false)
	for _, p := range partitions {
		if p.Device == "" || strings.HasPrefix(p.Device, "/dev/loop") {
			continue
		}
		u, err := disk.Usage(p.Mountpoint)
		if err != nil {
			continue
		}
		label := strings.TrimSuffix(p.Mountpoint, "/")
		if label == "" {
			label = "/"
		}
		disks[label] = 100 - u.UsedPercent
		if p.Mountpoint == "C:\\" || p.Mountpoint == "/" {
			v := 100 - u.UsedPercent
			life = &v
		}
	}
	return disks, life
}

func collectMetrics() Telemetry {
	t := Telemetry{
		Disks: map[string]float64{},
	}

	cpuPct, _ := cpu.Percent(0, false)
	if len(cpuPct) > 0 {
		t.CPU = cpuPct[0]
	}

	vm, _ := mem.VirtualMemory()
	if vm != nil {
		t.RAM = vm.UsedPercent
	}

	t.Temp = collectTemp()

	t.Disks, t.DiskLife = collectLegacyDisk()

	t.Smart = collectSmart()

	return t
}

func startSensorLoop() {
	for {
		sensorMu.Lock()
		t := collectMetrics()
		b, _ := json.Marshal(t)
		sensorOut = b
		sensorErr = nil
		sensorMu.Unlock()
		time.Sleep(10 * time.Second)
	}
}

func allowedIP(r *http.Request) bool {
	if cfg.ServerIP == "" {
		return true
	}
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		return false
	}
	ips, err := net.LookupIP(cfg.ServerIP)
	if err != nil {
		return host == cfg.ServerIP
	}
	for _, ip := range ips {
		if ip.String() == host {
			return true
		}
	}
	return false
}

func startHTTPServer(port int) {
	mux := http.NewServeMux()
	mux.HandleFunc("/metrics", func(w http.ResponseWriter, r *http.Request) {
		if !allowedIP(r) {
			http.Error(w, "forbidden", 403)
			return
		}
		sensorMu.Lock()
		out := sensorOut
		err := sensorErr
		sensorMu.Unlock()
		if err != nil {
			http.Error(w, "sensor error", 500)
			return
		}
		if out == nil {
			t := collectMetrics()
			out, _ = json.Marshal(t)
		}
		w.Header().Set("Content-Type", "application/json")
		w.Write(out)
	})
	mux.HandleFunc("/health", func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(200)
		io.WriteString(w, "ok")
	})
	addr := fmt.Sprintf(":%d", port)
	http.ListenAndServe(addr, mux)
}