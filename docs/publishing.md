# Publishing boxes

HashiCorp's registry, [HCP Vagrant](https://developer.hashicorp.com/hcp/docs/vagrant/hcp-vagrant-eol), takes no new boxes and closes on 31 December 2026. Vagrant itself does not need it: a box name and version come from a small JSON file, the catalogue, on any web server.

## The catalogue

```bash
just all almalinux-9
just catalogue almalinux-9 https://boxes.example.com
```

That writes `output/almalinux-9/almalinux-9.json`, which names each provider's file under the address you give, with its SHA-256. Upload it with the `.box` files, and people use:

```ruby
config.vm.box = "libre-devops/almalinux-9"
config.vm.box_url = "https://boxes.example.com/almalinux-9.json"
```

`vagrant box outdated` and `vagrant box update` then work, because the box remembers where its catalogue is.

| The server must | Why |
|---|---|
| Serve the catalogue as `application/json` | Vagrant takes anything else for a box file. GitHub's raw file view serves `text/plain`, so it does not work. |
| Take files of 1 to 2 GB | That is the size of a Linux box. |

To keep older versions available, add each new entry to the catalogue's `versions` list and leave the old files in place.

Do not publish the Windows box: see [its licensing](./windows-11.md#licensing).
