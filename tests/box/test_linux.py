"""Checks a VM started from a finished Linux box, signed in as Vagrant signs in: as the vagrant user,
with a well-known key. scripts/test.sh runs this."""

import pytest

VERSIONS = "terraform version && az version && pwsh -Version"


@pytest.fixture
def root(host):
    with host.sudo():
        yield host


def test_no_unit_failed(host):
    assert host.check_output("systemctl list-units --failed --plain --no-legend") == ""


def test_nothing_held_the_boot_up(root):
    """A service that waits for a device of another hypervisor holds every boot up for 90 seconds."""
    assert root.run("journalctl --boot _PID=1 --output cat --no-pager | grep '/start timed out'").stdout == ""


def test_sudo_asks_for_no_password(host):
    assert host.check_output("sudo -n id -u") == "0"


def test_a_shell_provisioner_can_run(host):
    """Vagrant uploads the script to /tmp and runs it there."""
    script = "printf '#!/bin/sh\\necho provisioned\\n' > /tmp/vagrant-shell && chmod +x /tmp/vagrant-shell && /tmp/vagrant-shell; rm -f /tmp/vagrant-shell"
    assert host.check_output(script) == "provisioned"


def test_the_box_says_what_it_is(host, box, pins):
    record = dict(line.split("=", 1) for line in host.file("/etc/vagrant-box").content_string.splitlines())
    assert record == {
        "BOX": box["box"],
        "VERSION": box["version"],
        "PACKER_IMAGES_COMMIT": pins["packer_images"]["commit"],
    }


def test_the_build_account_is_gone(host):
    assert not host.user("packer").exists


@pytest.mark.parametrize("setting", ["passwordauthentication no", "kbdinteractiveauthentication no"])
def test_the_well_known_password_does_not_work_over_ssh(root, setting):
    """Vagrant replaces the key on the first `vagrant up`, but the password stays."""
    assert setting in root.check_output("sshd -T -C user=vagrant,host=localhost,addr=127.0.0.1").splitlines()


def test_the_volumes_have_grown(host, box):
    mounts = {"home": "/home", "var": "/var", "var_tmp": "/var/tmp", "log": "/var/log"}
    for volume, size in box["volumes"].items():
        wanted = int(size.removesuffix("g")) * 1024**3
        found = int(host.check_output(f"df --output=size --block-size=1 {mounts[volume]} | tail -1"))
        # A file system is a little smaller than its volume.
        assert found > wanted * 0.9, f"{mounts[volume]} is {found} bytes"


@pytest.mark.parametrize("driver", ["hv_vmbus", "hv_storvsc", "hv_netvsc"])
def test_the_initramfs_can_start_on_hyperv(root, driver):
    """Without these the box starts under QEMU and hangs on Hyper-V, where CI cannot start it."""
    listing = root.check_output('if command -v lsinitrd >/dev/null; then lsinitrd; else lsinitramfs "/boot/initrd.img-$(uname -r)"; fi')
    assert f"/{driver}.ko" in listing


@pytest.mark.parametrize("name", ["rsync", "podman"])
def test_a_tool_is_installed(host, name):
    assert host.exists(name)


def test_the_firewall_and_mandatory_access_control_are_on(root):
    """The golden image's hardening is still there."""
    if root.exists("getenforce"):
        assert root.check_output("getenforce") == "Enforcing"
        assert root.service("firewalld").is_running
    else:
        assert root.check_output("aa-enabled") == "Yes"
        assert "Status: active" in root.check_output("ufw status")


def test_the_toolbox_container_runs_rootless(host, pins):
    """The image CI jobs run in, on the hardened system, as the vagrant user."""
    image = pins["container_images"]["toolbox"]
    host.run_expect([0], f"for attempt in 1 2 3; do podman pull --quiet {image} && exit 0; sleep 20; done; exit 1")
    output = host.check_output(f"podman run --rm {image} sh -c '{VERSIONS}'")
    for tool in ("Terraform v", "azure-cli", "PowerShell 7"):
        assert tool in output, output
