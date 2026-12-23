# Publishing boxes

HashiCorp's registry, [HCP Vagrant](https://developer.hashicorp.com/hcp/docs/vagrant/hcp-vagrant-eol), takes no new boxes and closes on 31 December 2026. Vagrant itself does not need it: a box name and version come from a small JSON file, the catalogue, on any web server.

Here the box files go in GitHub releases and the catalogues on GitHub Pages.

## Which boxes are published

`publish` in each `box.yml` says whether the release workflow may publish it.

| Box | Published | Why |
|---|---|---|
| `libre-devops/el9` | Yes | It is built from AlmaLinux OS 9 packages. [AlmaLinux's trademark policy](https://almalinux.org/p/the-almalinux-os-trademark-usage-policy/) does not let a modified image go out under its name, so the box has a neutral one. It is not an AlmaLinux OS release, and the AlmaLinux OS Foundation has no part in it. |
| `libre-devops/ubuntu-24.04` | No | [Canonical's policy](https://canonical.com/legal/intellectual-property-policy) requires its approval for a modified image that uses the Ubuntu name. |
| `libre-devops/windows-11`, `libre-devops/windows-server-2025` | Never | Windows cannot be redistributed. [Build them yourself](./windows.md). |

Building any of them for yourself is fine.

## Publish a box

Raise its version first: see [CONTRIBUTING](../CONTRIBUTING.md#release-a-box-version). Then, from a machine signed in to GitHub with `gh`:

```bash
just release el9
```

That starts the [release workflow](../.github/workflows/release.yml) on `main`, which:

1. stops if the box is not marked `publish: true`, or if its version is already released,
2. builds the box and runs every CI test on it,
3. signs a record of where each file was built, which `gh attestation verify` checks,
4. puts the files, their SHA-256s and a catalogue in a release tagged `<box>-<version>`,
5. merges every release's catalogue into one for each box, and deploys them to GitHub Pages,
6. checks that the new version is there and its files can be downloaded.

People then use:

```ruby
config.vm.box = "libre-devops/el9"
config.vm.box_url = "https://libre-devops.github.io/vagrant-boxes/el9.json"
```

`vagrant box outdated` and `vagrant box update` work, because the box remembers where its catalogue is.

To withdraw a version, delete its release and run the workflow with no box: `gh workflow run release.yml`.

A release file must be under 2 GiB. `just package` fails for a published box that is larger.

## Host a box yourself

```bash
just all el9
just catalogue el9 https://boxes.example.com
```

That writes `output/el9/el9.json`, which names each provider's file under the address you give, with its SHA-256. Upload it with the `.box` files, and set `config.vm.box_url` to its address.

| The server must | Why |
|---|---|
| Serve the catalogue as `application/json` | Vagrant takes anything else for a box file. GitHub's raw file view serves `text/plain`, so it does not work. |
| Take files of 1 to 2 GB | That is the size of a Linux box. The Windows one is about 23 GB. |

To keep older versions available, add each new entry to the catalogue's `versions` list and leave the old files in place.
