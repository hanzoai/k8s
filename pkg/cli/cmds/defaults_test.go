package cmds

import (
	"strings"
	"testing"

	"github.com/k3s-io/k3s/pkg/version"
	"github.com/urfave/cli/v2"
)

func TestDefaultHanzoFlagPaths(t *testing.T) {
	if want := "/etc/hanzo/" + version.Program + "/config.yaml"; ConfigFlag.Value != want {
		t.Errorf("ConfigFlag.Value = %q, want %q", ConfigFlag.Value, want)
	}
	if want := "/etc/hanzo/" + version.Program + "/registries.yaml"; PrivateRegistryFlag.Value != want {
		t.Errorf("PrivateRegistryFlag.Value = %q, want %q", PrivateRegistryFlag.Value, want)
	}
	if want := "/var/lib/hanzo/credentialprovider/bin"; ImageCredProvBinDirFlag.Value != want {
		t.Errorf("ImageCredProvBinDirFlag.Value = %q, want %q", ImageCredProvBinDirFlag.Value, want)
	}
	if want := "/var/lib/hanzo/credentialprovider/config.yaml"; ImageCredProvConfigFlag.Value != want {
		t.Errorf("ImageCredProvConfigFlag.Value = %q, want %q", ImageCredProvConfigFlag.Value, want)
	}
	if !strings.Contains(DataDirFlag.Usage, "/var/lib/hanzo/"+version.Program) ||
		!strings.Contains(DataDirFlag.Usage, "${HOME}/.hanzo/"+version.Program) {
		t.Errorf("DataDirFlag.Usage does not reference Hanzo default paths: %q", DataDirFlag.Usage)
	}
	if strings.Contains(DataDirFlag.Usage, "rancher") {
		t.Errorf("DataDirFlag.Usage contains legacy rancher reference: %q", DataDirFlag.Usage)
	}

	agentCmd := NewAgentCommand(nil)
	var agentDataDir string
	for _, f := range agentCmd.Flags {
		if sf, ok := f.(*cli.StringFlag); ok && sf.Name == "data-dir" {
			agentDataDir = sf.Value
			break
		}
	}
	if want := "/var/lib/hanzo/" + version.Program; agentDataDir != want {
		t.Errorf("agent --data-dir default = %q, want %q", agentDataDir, want)
	}
}
