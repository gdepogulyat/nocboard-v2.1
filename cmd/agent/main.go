package main

import (
"context"
"embed"
"encoding/json"
"flag"
"fmt"
"io/fs"
"log"
"net"
"net/http"
"os"
"os/exec"
"path/filepath"
"runtime"
"strconv"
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

type Config struct {
Port     int    `json:"port"`
ServerIP string `json:"server_ip"`
}

type Telemetry struct {
Hostname string         `json:"hostname"`
OS       string         `json:"os"`
CPU      float64        `json:"cpu"`
RAM      float64        `json:"ram"`
Temp     *float64       `json:"temp"`
DiskLife *float64       `json:"disk_life"`
Disks    map[string]int `json:"disks"`
}

var cfg Config

var (
sensorMu    sync.Mutex
sensorCache = map[string]*float64{}
)

func appDir() string {
exe, err := os.Executable()
if err != nil {
return "."
}
return filepath.Dir(exe)
}

func configPath() string { return filepath.Join(appDir(), "agent_config.json") }

func loadConfig() {
cfg = Config{Port: 9105}
if b, err := os.ReadFile(configPath()); err == nil {
_ = json.Unmarshal(b, &cfg)
}
}

func saveConfig(c Config) error {
b, err := json.MarshalIndent(c, "", "  ")
if err != nil {
return err
}
return os.WriteFile(configPath(), b, 0600)
}

func extractAssets() {
sub, err := fs.Sub(assetsFS, "assets")
if err != nil {
return
}
entries, _ := fs.ReadDir(sub, ".")
for _, e := range entries {
if e.IsDir() {
continue
}
data, err := fs.ReadFile(sub, e.Name())
if err == nil {
dst := filepath.Join(appDir(), e.Name())
_ = os.WriteFile(dst, data, 0755)
}
}
if runtime.GOOS == "linux" {
_ = os.WriteFile("/etc/sudoers.d/nocboard-agent", []byte("ALL ALL=(ALL) NOPASSWD: /usr/sbin/smartctl\n"), 0440)
}
}

type program struct{}

func (p *program) Start(s service.Service) error { go p.run(); return nil }
func (p *program) Stop(s service.Service) error  { return nil }

func (p *program) run() {
http.HandleFunc("/metrics", func(w http.ResponseWriter, r *http.Request) {
if cfg.ServerIP != "" {
host, _, err := net.SplitHostPort(r.RemoteAddr)
if err == nil && host != cfg.ServerIP && host != "127.0.0.1" && host != "::1" {
allowed := false
if ips, err := net.LookupIP(cfg.ServerIP); err == nil {
for _, ip := range ips {
if ip.String() == host {
allowed = true
break
}
}
}
if !allowed {
http.Error(w, "Forbidden", http.StatusForbidden)
return
}
}
}
w.Header().Set("Content-Type", "application/json")
_ = json.NewEncoder(w).Encode(collectMetrics())
})
log.Fatal(http.ListenAndServe(fmt.Sprintf(":%d", cfg.Port), nil))
}

func runSensor(metric string) *float64 {
sensorMu.Lock()
if cached, ok := sensorCache[metric]; ok {
sensorMu.Unlock()
return cached
}
sensorMu.Unlock()

ctx, cancel := context.WithTimeout(context.Background(), 6*time.Second)
defer cancel()

var cmd *exec.Cmd
if runtime.GOOS == "windows" {
ps := filepath.Join(appDir(), "get_hw.ps1")
psExe := "powershell.exe"
if _, err := os.Stat(`C:\Windows\Sysnative\WindowsPowerShell\v1.0\powershell.exe`); err == nil {
psExe = `C:\Windows\Sysnative\WindowsPowerShell\v1.0\powershell.exe`
}
cmd = exec.CommandContext(ctx, psExe, "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ps, metric)
} else {
sh := filepath.Join(appDir(), "get_hw.sh")
cmd = exec.CommandContext(ctx, "/bin/bash", sh, metric)
}

out, err := cmd.Output()
if err != nil {
return nil
}
v, err := strconv.ParseFloat(strings.TrimSpace(string(out)), 64)
if err != nil || v < 0 {
return nil
}

sensorMu.Lock()
sensorCache[metric] = &v
sensorMu.Unlock()
return &v
}

func collectMetrics() Telemetry {
hn, _ := os.Hostname()
t := Telemetry{Hostname: hn, OS: runtime.GOOS, Disks: make(map[string]int)}

if cpuPct, err := cpu.Percent(500*time.Millisecond, false); err == nil && len(cpuPct) > 0 {
t.CPU = cpuPct[0]
}
if vm, err := mem.VirtualMemory(); err == nil {
t.RAM = vm.UsedPercent
}
if parts, err := disk.Partitions(false); err == nil {
for _, p := range parts {
if strings.Contains(strings.ToLower(p.Fstype), "swap") || strings.Contains(p.Mountpoint, "/snap") {
continue
}
if usage, err := disk.Usage(p.Mountpoint); err == nil && usage.Total > 0 {
name := p.Mountpoint
if runtime.GOOS == "windows" {
name = strings.TrimSuffix(strings.ToUpper(name), `\`)
}
freePct := int(100.0 - usage.UsedPercent + 0.5)
if freePct < 0 {
freePct = 0
}
t.Disks[name] = freePct
}
}
}

t.Temp = runSensor("temp")
t.DiskLife = runSensor("disk")
return t
}

func openFirewallPort(port int) {
if runtime.GOOS == "windows" {
rule := fmt.Sprintf("NocBoard Agent %d", port)
_ = exec.Command("netsh", "advfirewall", "firewall", "delete", "rule", "name="+rule).Run()
_ = exec.Command("netsh", "advfirewall", "firewall", "add", "rule",
"name="+rule, "dir=in", "action=allow", "protocol=TCP",
fmt.Sprintf("localport=%d", port), "profile=any").Run()
} else {
_ = exec.Command("ufw", "allow", fmt.Sprintf("%d/tcp", port)).Run()
}
}

func main() {
loadConfig()
s, _ := service.New(&program{}, &service.Config{
Name:        "NocBoardAgent",
DisplayName: "NocBoard Monitoring Agent",
Description: "Lightweight hardware telemetry agent for NocBoard.",
})

if len(os.Args) > 1 {
switch os.Args[1] {
case "install":
fs := flag.NewFlagSet("install", flag.ExitOnError)
port := fs.Int("port", 9105, "Port")
srv := fs.String("server", "", "Allowed Server IP")
_ = fs.Parse(os.Args[2:])
extractAssets()
_ = saveConfig(Config{Port: *port, ServerIP: *srv})
openFirewallPort(*port)
_ = service.Control(s, "stop")
_ = service.Control(s, "uninstall")
if err := service.Control(s, "install"); err != nil {
log.Fatal(err)
}
if err := service.Control(s, "start"); err != nil {
log.Fatal(err)
}
fmt.Printf("NocBoard Agent installed on port %d\n", *port)
return
case "uninstall":
_ = service.Control(s, "stop")
_ = service.Control(s, "uninstall")
return
}
}

if _, err := os.Stat(filepath.Join(appDir(), "get_hw.ps1")); err != nil && runtime.GOOS == "windows" {
extractAssets()
}
_ = s.Run()
}
