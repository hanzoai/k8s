package datadir

import (
	"path/filepath"
	"strings"
	"testing"

	"github.com/k3s-io/k3s/pkg/version"
)

func TestDefaultHanzoPaths(t *testing.T) {
	if want := "/var/lib/hanzo/" + version.Program; DefaultDataDir != want {
		t.Fatalf("DefaultDataDir = %q, want %q", DefaultDataDir, want)
	}
	if want := "${HOME}/.hanzo/" + version.Program; DefaultHomeDataDir != want {
		t.Fatalf("DefaultHomeDataDir = %q, want %q", DefaultHomeDataDir, want)
	}
	if want := "/etc/hanzo/" + version.Program + "/" + version.Program + ".yaml"; GlobalConfig != want {
		t.Fatalf("GlobalConfig = %q, want %q", GlobalConfig, want)
	}
	for name, val := range map[string]string{
		"DefaultDataDir":     DefaultDataDir,
		"DefaultHomeDataDir": DefaultHomeDataDir,
		"HomeConfig":         HomeConfig,
		"GlobalConfig":       GlobalConfig,
	} {
		if strings.Contains(val, "rancher") {
			t.Errorf("%s contains legacy rancher path: %q", name, val)
		}
	}
}

func TestLocalHomeForceLocal(t *testing.T) {
	tmp := t.TempDir()
	t.Setenv("HOME", tmp)

	got, err := LocalHome("", true)
	if err != nil {
		t.Fatalf("LocalHome failed: %v", err)
	}
	want := filepath.Join(tmp, ".hanzo", version.Program)
	if got != want {
		t.Fatalf("LocalHome(\"\", true) = %q, want %q", got, want)
	}
}
