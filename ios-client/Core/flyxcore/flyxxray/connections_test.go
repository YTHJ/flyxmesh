package flyxxray

import (
	"bufio"
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func TestRouteHistory(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(204) }))
	defer srv.Close()
	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	addr := l.Addr()
	l.Close()
	config := fmt.Sprintf(`{
        "log":{"access":"none","loglevel":"warning"},
        "inbounds":[{"tag":"http","protocol":"http","listen":"127.0.0.1","port":%d}],
        "outbounds":[
            {"tag":"direct","protocol":"freedom"},
            {"tag":"reject","protocol":"blackhole"},
            {"tag":"test proxy","protocol":"http","settings":{"servers":[{"address":"127.0.0.1","port":%d}]}}
        ],
        "routing":{"rules":[
            {"type":"field","domain":["domain:proxy.invalid"],"outboundTag":"test proxy"},
            {"type":"field","domain":["domain:invalid"],"outboundTag":"reject"}
        ]}
    }`, addr.(*net.TCPAddr).Port, srv.Listener.Addr().(*net.TCPAddr).Port)
	if err := Start(config); err != nil {
		t.Fatal(err)
	}
	defer Stop()
	// Starting a temporary diagnostic instance must not displace the runtime's logger.
	probe, err := StartDiagnosticProxy(`{"outbounds":[{"protocol":"freedom"}]}`)
	if err != nil {
		t.Fatal(err)
	}
	probe.Close()
	for _, tc := range []struct{ target, host, want string }{
		{srv.URL + "/secret?token=hidden", "127.0.0.1", "direct"},
		{"http://blocked.invalid/", "blocked.invalid", "reject"},
		{"http://proxy.invalid/", "proxy.invalid", "test proxy"},
	} {
		conn, err := net.DialTimeout("tcp", addr.String(), time.Second)
		if err != nil {
			t.Fatal(err)
		}
		conn.SetDeadline(time.Now().Add(2 * time.Second))
		fmt.Fprintf(conn, "GET %s HTTP/1.1\r\nHost: %s\r\nConnection: close\r\n\r\n", tc.target, strings.Split(strings.TrimPrefix(tc.target, "http://"), "/")[0])
		bufio.NewReader(conn).ReadString('\n')
		conn.Close()
		events := ReadConnections()
		var rows []routeEvent
		if err := json.Unmarshal([]byte(events), &rows); err != nil || len(rows) == 0 || rows[0].Host != tc.host || rows[0].Outbound != tc.want || strings.Contains(events, "secret") || strings.Contains(events, "hidden") {
			t.Fatalf("bad events: %s", events)
		}
	}
	conn, err := net.DialTimeout("tcp", addr.String(), time.Second)
	if err != nil {
		t.Fatal(err)
	}
	conn.SetDeadline(time.Now().Add(2 * time.Second))
	fmt.Fprint(conn, "CONNECT proxy.invalid:443 HTTP/1.1\r\nHost: proxy.invalid:443\r\n\r\n")
	// Do not rely on CONNECT 200 alone. Xray can accept the request before dispatching.
	reader := bufio.NewReader(conn)
	reader.ReadString('\n')
	conn.Write([]byte("test"))
	for until := time.Now().Add(time.Second); time.Now().Before(until); {
		if strings.Contains(ReadConnections(), `"port":443`) {
			break
		}
		time.Sleep(5 * time.Millisecond)
	}
	conn.Close()
	var snapshot []routeEvent
	if err := json.Unmarshal([]byte(ReadConnections()), &snapshot); err != nil || len(snapshot) != 4 || snapshot[0].Host != "proxy.invalid" || snapshot[0].Port != 443 || snapshot[0].Outbound != "test proxy" {
		t.Fatalf("bad CONNECT: %v", snapshot)
	}
	Stop()
	if ReadConnections() != "[]" {
		t.Error("history survived stop")
	}
}
