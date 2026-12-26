package model

import "time"

type Map = map[string]any
type Envelope struct {
	OK        bool      `json:"ok"`
	Data      any       `json:"data,omitempty"`
	Error     *Error    `json:"error,omitempty"`
	Timestamp time.Time `json:"timestamp"`
}

type Error struct {
	Code    string `json:"code"`
	Message string `json:"message"`
}

type Device struct {
	ID        string     `json:"id"`
	Name      string     `json:"name"`
	Type      string     `json:"type"`
	Online    bool       `json:"online"`
	LastSeen  *time.Time `json:"last_seen"`
	LatencyMS int64      `json:"latency_ms"`
	Error     string     `json:"error"`
}

type Point struct {
	TS  time.Time `json:"ts"`
	Avg float64   `json:"avg"`
	Min float64   `json:"min"`
	Max float64   `json:"max"`
}

type Series struct {
	DeviceID   string  `json:"device_id"`
	Metric     string  `json:"metric"`
	Range      string  `json:"range"`
	Resolution string  `json:"resolution"`
	Unit       string  `json:"unit"`
	Points     []Point `json:"points"`
}

type Alert struct {
	ID        int64     `json:"id"`
	DeviceID  string    `json:"device_id"`
	Rule      string    `json:"rule"`
	Level     string    `json:"level"`
	Message   string    `json:"message"`
	Timestamp time.Time `json:"timestamp"`
}

type Event struct {
	Channel  string    `json:"channel"`
	DeviceID string    `json:"device_id"`
	TS       time.Time `json:"ts"`
	Payload  any       `json:"payload"`
}

type Cluster struct {
	Nodes     []Node     `json:"nodes"`
	Resources []Resource `json:"resources"`
	Storages  []Map      `json:"storages"`
}

type Node struct {
	Name      string    `json:"name"`
	Status    string    `json:"status"`
	CPUPct    float64   `json:"cpu_pct"`
	MemUsed   int64     `json:"mem_used"`
	MemTotal  int64     `json:"mem_total"`
	DiskUsed  int64     `json:"disk_used"`
	DiskTotal int64     `json:"disk_total"`
	Uptime    int64     `json:"uptime"`
	LoadAvg   []float64 `json:"load_avg"`
}

type Resource struct {
	VMID      int64   `json:"vmid"`
	Name      string  `json:"name"`
	Type      string  `json:"type"`
	Node      string  `json:"node"`
	Status    string  `json:"status"`
	CPUPct    float64 `json:"cpu_pct"`
	MemUsed   int64   `json:"mem_used"`
	MemTotal  int64   `json:"mem_total"`
	NetIn     int64   `json:"net_in"`
	NetOut    int64   `json:"net_out"`
	DiskRead  int64   `json:"disk_read"`
	DiskWrite int64   `json:"disk_write"`
	Uptime    int64   `json:"uptime"`
}

type NAS struct {
	Hostname  string     `json:"hostname"`
	Version   string     `json:"version"`
	UptimeSec int64      `json:"uptime_sec"`
	CPUPct    float64    `json:"cpu_pct"`
	MemUsed   int64      `json:"mem_used"`
	MemTotal  int64      `json:"mem_total"`
	Pools     []Pool     `json:"pools"`
	Disks     []Disk     `json:"disks"`
	Alerts    []NASAlert `json:"alerts"`
}

type Pool struct {
	Name       string  `json:"name"`
	Status     string  `json:"status"`
	Healthy    bool    `json:"healthy"`
	UsedBytes  int64   `json:"used_bytes"`
	TotalBytes int64   `json:"total_bytes"`
	UsedPct    float64 `json:"used_pct"`
}

type Disk struct {
	Name        string  `json:"name"`
	Model       string  `json:"model"`
	Serial      string  `json:"serial"`
	SizeBytes   int64   `json:"size_bytes"`
	TempC       float64 `json:"temp_c"`
	SmartStatus string  `json:"smart_status"`
}

type NASAlert struct {
	UUID      string `json:"uuid"`
	Level     string `json:"level"`
	Formatted string `json:"formatted"`
	Datetime  string `json:"datetime"`
	Dismissed bool   `json:"dismissed"`
}

type Router struct {
	Identity   string      `json:"identity"`
	BoardName  string      `json:"board_name"`
	Version    string      `json:"version"`
	Uptime     string      `json:"uptime"`
	CPULoad    float64     `json:"cpu_load"`
	MemUsed    int64       `json:"mem_used"`
	MemTotal   int64       `json:"mem_total"`
	TempC      float64     `json:"temp_c"`
	Interfaces []Interface `json:"interfaces"`
	DHCPLeases []Map       `json:"dhcp_leases"`
}

type Interface struct {
	Name      string  `json:"name"`
	Type      string  `json:"type"`
	Running   bool    `json:"running"`
	Disabled  bool    `json:"disabled"`
	RxBps     float64 `json:"rx_bps"`
	TxBps     float64 `json:"tx_bps"`
	RxBytes   int64   `json:"rx_bytes"`
	TxBytes   int64   `json:"tx_bytes"`
	LinkDowns int64   `json:"link_downs"`
}

type Wrt struct {
	Hostname   string      `json:"hostname"`
	Model      string      `json:"model"`
	Release    string      `json:"release"`
	UptimeSec  int64       `json:"uptime_sec"`
	Load       []float64   `json:"load"`
	MemUsed    int64       `json:"mem_used"`
	MemTotal   int64       `json:"mem_total"`
	TempC      float64     `json:"temp_c"`
	Interfaces []Interface `json:"interfaces"`
}

type Clash struct {
	Version          string  `json:"version"`
	Mode             string  `json:"mode"`
	AllowLan         bool    `json:"allow_lan"`
	LogLevel         string  `json:"log_level"`
	Ipv6             bool    `json:"ipv6"`
	TunEnabled       bool    `json:"tun_enabled"`
	MemoryBytes      int64   `json:"memory_bytes"`
	UpBps            float64 `json:"up_bps"`
	DownBps          float64 `json:"down_bps"`
	ConnectionsCount int     `json:"connections_count"`
	UploadTotal      int64   `json:"upload_total"`
	DownloadTotal    int64   `json:"download_total"`
}

type Switch struct {
	SysName    string  `json:"sys_name"`
	SysDescr   string  `json:"sys_descr"`
	UptimeSec  int64   `json:"uptime_sec"`
	PoeTotalW  float64 `json:"poe_total_w"`
	Interfaces []Port  `json:"interfaces"`
}
type Port struct {
	Index     int     `json:"index"`
	Name      string  `json:"name"`
	Alias     string  `json:"alias"`
	Type      string  `json:"type"`
	Running   bool    `json:"running"`
	SpeedMbps uint64  `json:"speed_mbps"`
	RxBps     float64 `json:"rx_bps"`
	TxBps     float64 `json:"tx_bps"`
	RxBytes   uint64  `json:"rx_bytes"`
	TxBytes   uint64  `json:"tx_bytes"`
	PoeW      float64 `json:"poe_w"`
}
type Zone struct {
	ID        string `json:"id"`
	Name      string `json:"name"`
	SortOrder int    `json:"sort_order"`
}
type Placement struct {
	DeviceID   string `json:"device_id"`
	ZoneID     string `json:"zone_id"`
	ParentID   string `json:"parent_id"`
	UplinkPort string `json:"uplink_port"`
}
type Layout struct {
	Zones      []Zone      `json:"zones"`
	Placements []Placement `json:"placements"`
}
type Preference struct {
	Name   string `json:"name"`
	Alias  string `json:"alias"`
	Pinned bool   `json:"pinned"`
	Hidden bool   `json:"hidden"`
}
