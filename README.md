# ubuntu-setup v1.1

> Written for Ubuntu 26.04. Previous versions were tested against 20.04, 22.04 and 24.04.
> Ghostty is left out on releases that do not package it.

The **bash** script `ubuntu.sh` is designed to offer minimal user interaction and install the following on Ubuntu.

Running it in 1 line:

``` bash
sudo apt-get update && sudo apt-get install -y -q wget && /bin/bash -c "$(wget --no-cache -O- https://raw.githubusercontent.com/manuelgustavo/ubuntu-setup/main/ubuntu.sh)"
```

## Visual changes

### Dark Theme

Yaru-dark is set as default.

### Gnome Extensions

- ArcMenu
- Burn My Windows
- Coverflow Alt-Tab
- Dash to Panel
- No overview at start-up
- system-monitor-next
- Removable Drive Menu

> During installation, gnome extensions need user confirmation.

### Ghostty

Install and configure Ghostty as the default terminal, with the **MesloLGS NF** font and a cursor trail shader.

An existing Ghostty configuration is kept.

> The shader comes from [ghostty-cursor-trails](https://github.com/hced/ghostty-cursor-trails) (MIT license).

## Applications
### oh-my-zsh

It will setup **zsh** and configure **oh-my-zsh** as the default shell with the **Powerlevel10k** theme and the following plugins configured:

- z
- bundler
- dotenv
- zsh-autosuggestions
- command-not-found
- git-open
- zsh-syntax-highlighting

> An existing `~/.zshrc` is backed up before being replaced.

### VSCode (C++, bash)

Setup and install **VSCode**.

Several extensions are installed on it with the aim of **c++**, and **bash** development.

> For a complete list, see <https://raw.githubusercontent.com/manuelgustavo/vscode-extensions/main/vscode-extensions.sh>.
