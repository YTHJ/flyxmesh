package flyxxray

import (
	"encoding/json"
	"net/url"
	"strconv"
	"strings"
	"sync"
	"time"

	applog "github.com/xtls/xray-core/app/log"
	"github.com/xtls/xray-core/common/log"
	xnet "github.com/xtls/xray-core/common/net"
	"github.com/xtls/xray-core/common/uuid"
	"github.com/xtls/xray-core/core"
)

// AccessMessage.To may be a URL containing credentials and query strings.
// Extract only the destination and the actual dispatch tag. Never format the message.
type routeEvent struct {
	ID       string `json:"id"`
	Start    int64  `json:"start"`
	Host     string `json:"host"`
	Port     int    `json:"port"`
	Network  string `json:"network"`
	Outbound string `json:"outbound"`
}

type routeHistory struct {
	*applog.Instance
	mu     sync.Mutex
	events []routeEvent
}

func observe(instance *core.Instance) *routeHistory {
	logger, ok := instance.GetFeature((*applog.Instance)(nil)).(*applog.Instance)
	if !ok {
		return nil
	}
	result := &routeHistory{Instance: logger}
	log.RegisterHandler(result)
	return result
}

func (h *routeHistory) Handle(message log.Message) {
	access, ok := message.(*log.AccessMessage)
	if !ok {
		h.Instance.Handle(message)
		return
	}
	if access.Status != log.AccessAccepted {
		return
	}
	inbound, rest, ok := strings.Cut(access.Detour, " ")
	if !ok || (inbound != "http" && inbound != "socks") {
		return
	}
	_, tag, ok := strings.Cut(rest, " ")
	if !ok || tag == "" {
		return
	}
	var e routeEvent
	switch dst := access.To.(type) {
	case *url.URL:
		if dst == nil {
			return
		}
		e.Host = dst.Hostname()
		e.Port, _ = strconv.Atoi(dst.Port())
		if e.Port == 0 {
			e.Port = 80
		}
		e.Network = "tcp"
	case xnet.Destination:
		e.Host = dst.Address.String()
		e.Port = int(dst.Port)
		e.Network = strings.ToLower(dst.Network.String())
	default:
		return
	}
	if e.Host == "" || len(e.Host) > 255 || strings.ContainsAny(e.Host, "/?#@\r\n") {
		return
	}
	e.Outbound = tag
	e.Start = time.Now().UnixMilli()
	id := uuid.New()
	e.ID = id.String()
	h.mu.Lock()
	defer h.mu.Unlock()
	if len(h.events) < 100 {
		h.events = append(h.events, routeEvent{})
	}
	copy(h.events[1:], h.events)
	h.events[0] = e
}

// ReadConnections returns recent route decisions for the active runtime only.
func ReadConnections() string {
	runtimeState.Lock()
	h := runtimeState.history
	runtimeState.Unlock()
	if h == nil {
		return "[]"
	}
	h.mu.Lock()
	defer h.mu.Unlock()
	if len(h.events) == 0 {
		return "[]"
	}
	data, _ := json.Marshal(h.events)
	return string(data)
}

// Called with the runtime lock held. Release the process-wide reference too.
func clearHistory() {
	if h := runtimeState.history; h != nil {
		log.RegisterHandler(h.Instance)
		runtimeState.history = nil
	}
}
