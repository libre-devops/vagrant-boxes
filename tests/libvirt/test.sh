#!/usr/bin/env bash
# Runs in the container: adds a box from its catalogue, brings two VMs up from it and checks them.
#
# Usage: test-box <catalogue> <name> <version>

set -euo pipefail

catalogue=${1:?usage: test-box <catalogue> <name> <version>}
name=${2:?usage: test-box <catalogue> <name> <version>}
version=${3:?usage: test-box <catalogue> <name> <version>}

step() { printf '[%(%H:%M:%S)T] %s\n' -1 "$*"; }
in_vm() { vagrant ssh "$1" --command "$2" 2>/dev/null | tr -d '\r'; }
check() {
	if [[ $2 != "$3" ]]; then
		echo "$1 is '$2', not '$3'" >&2
		exit 1
	fi
	step "$1: $2"
}

virtlogd --daemon
LD_PRELOAD=/usr/local/lib/keepgroups.so libvirtd --daemon
timeout 30 bash -c 'until virsh --quiet list >/dev/null 2>&1; do sleep 1; done'

step "Adding $name $version"
vagrant box add "$catalogue" --provider libvirt --box-version "$version" | grep -v Progress

mkdir -p /work
cd /work
cat >Vagrantfile <<VAGRANTFILE
Vagrant.configure("2") do |config|
  config.vm.box = "$name"
  config.vm.box_version = "$version"
  config.vm.provider("libvirt") { |libvirt| libvirt.memory = 2048 }
  config.vm.provision "shell", inline: "echo provisioned > /var/tmp/provisioned"
  %w[box-test-1 box-test-2].each do |name|
    config.vm.define(name) { |machine| machine.vm.hostname = name }
  end
end
VAGRANTFILE

step "Bringing two VMs up"
started=$SECONDS
vagrant up --provider libvirt
step "Both are up after $((SECONDS - started)) s"

identities=()
for machine in box-test-1 box-test-2; do
	check "Name" "$(in_vm "$machine" hostname)" "$machine"
	check "Provisioner" "$(in_vm "$machine" 'sudo cat /var/tmp/provisioned')" provisioned
	identities+=("$(in_vm "$machine" 'cat /etc/machine-id')")
done
if [[ -z ${identities[0]} || ${identities[0]} == "${identities[1]}" ]]; then
	echo "Two VMs from the box share one identity, '${identities[0]}'" >&2
	exit 1
fi
step "Each VM has an identity of its own"

step "Restarting box-test-1"
vagrant reload box-test-1
check "Name after a restart" "$(in_vm box-test-1 hostname)" box-test-1

step "Destroying the VMs"
vagrant destroy --force
check "VMs left" "$(virsh --quiet list --all --name | grep -c . || true)" 0
step "$name $version passed on libvirt"
