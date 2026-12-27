#!/bin/bash
#set -x
set -euo pipefail

# Set UBUNTU_SETUP_BRANCH to download the files from another branch, e.g. to test it before merging.
REPO_URL="https://raw.githubusercontent.com/manuelgustavo/ubuntu-setup/${UBUNTU_SETUP_BRANCH:-main}"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

installed=""
not_installed=""
failed=""

# download <url> <destination>
# The destination is only replaced once the download succeeds. If it exists and differs, it's backed up.
download()
{
    local url="${1}"
    local destination="${2}"
    local temp_file="${TMP_DIR}/download"

    if ! wget --no-cache -nv -O "${temp_file}" "${url}"
    then
        echo "ERROR: cannot download ${url}" >&2
        return 1
    fi

    mkdir -p "$(dirname "${destination}")"
    if [[ -f "${destination}" ]] && ! cmp -s "${temp_file}" "${destination}"
    then
        local backup
        backup="${destination}.bak.$(date +%Y%m%d%H%M%S)"
        echo "Backing up ${destination} to ${backup}"
        cp -p "${destination}" "${backup}"
    fi
    cp "${temp_file}" "${destination}"
}

# clone_if_missing <url> <destination>
clone_if_missing()
{
    if [[ ! -d "${2}" ]]
    then
        git clone --quiet --depth 1 "${1}" "${2}"
    fi
}

install_brave()
{
    local app_name="brave-browser"
    if command -v "$app_name" &> /dev/null; then
        echo "Skipping Brave -- already installed."
        not_installed+="Brave\n"
    else
        echo "Installing Brave"
        sudo curl -fsSLo /usr/share/keyrings/brave-browser-archive-keyring.gpg https://brave-browser-apt-release.s3.brave.com/brave-browser-archive-keyring.gpg
        sudo curl -fsSLo /etc/apt/sources.list.d/brave-browser-release.sources https://brave-browser-apt-release.s3.brave.com/brave-browser.sources
        sudo apt-get update -q
        sudo apt-get install -y -q brave-browser
        installed+="Brave\n"
    fi
}

set_dark_theme()
{
    echo "Setting up theme to Yaru-dark"
    local release
    release="$(lsb_release -rs)"
    case "${release}" in
        20.04)
            gsettings set org.gnome.desktop.interface gtk-theme 'Yaru-dark'
            installed+="Dark Theme\n"
            ;;
        22.04|24.04|26.04)
            gsettings set org.gnome.desktop.interface gtk-theme 'Yaru-dark' # Legacy apps, can specify an accent such as Yaru-olive-dark
            gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark' # new apps
            installed+="Dark Theme\n"
            ;;
        *)
            echo "Cannot setup theme for Ubuntu ${release}!"
            not_installed+="Dark Theme\n"
            ;;
    esac
}

install_oh_my_zsh()
{
    local zsh_dir="$HOME/.oh-my-zsh"
    local plugins_dir="${ZSH_CUSTOM:-${zsh_dir}/custom}/plugins"
    local fresh_install=false

    sudo apt-get install -y -q zsh locales

    if [[ ! -f "${zsh_dir}/oh-my-zsh.sh" ]]
    then
        fresh_install=true
    fi

    # Before oh-my-zsh itself, so that an interrupted run is picked up by the next one.
    if [[ ! -f "$HOME/.extrc" ]]
    then
        download "${REPO_URL}/zsh/.extrc" "$HOME/.extrc"
    fi
    if [[ "${fresh_install}" = true ]] || [[ ! -f "$HOME/.zshrc" ]]
    then
        download "${REPO_URL}/zsh/.zshrc" "$HOME/.zshrc"
    fi

    if [[ "${fresh_install}" = true ]]
    then
        echo "Installing oh-my-zsh"
        if [[ -d "${zsh_dir}" ]]
        then
            # Incomplete installation: the oh-my-zsh installer refuses to run if the directory exists.
            mv "${zsh_dir}" "${zsh_dir}.bak.$(date +%Y%m%d%H%M%S)"
        fi
        download "https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh" "${TMP_DIR}/install-oh-my-zsh.sh"
        ZSH="${zsh_dir}" sh "${TMP_DIR}/install-oh-my-zsh.sh" --unattended --skip-chsh --keep-zshrc
        installed+="oh-my-zsh\n"
    else
        echo "If you want to reinstall oh-my-zsh, delete the ~/.oh-my-zsh directory"
        not_installed+="oh-my-zsh\n"
    fi

    clone_if_missing https://github.com/zsh-users/zsh-syntax-highlighting.git "${plugins_dir}/zsh-syntax-highlighting"
    clone_if_missing https://github.com/zsh-users/zsh-autosuggestions.git "${plugins_dir}/zsh-autosuggestions"
    clone_if_missing https://github.com/paulirish/git-open.git "${plugins_dir}/git-open"

    # Change the default shell
    local user_name
    local current_shell
    user_name="$(id -un)"
    current_shell="$(getent passwd "${user_name}" | cut -d: -f7)"
    if [[ "${current_shell}" != */zsh ]]
    then
        sudo usermod -s "$(command -v zsh)" "${user_name}"
    fi
}

# Needs to run after install_oh_my_zsh
install_powerlevel10k()
{
    local theme_dir="${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}/themes/powerlevel10k"

    if [[ -d "${theme_dir}" ]] && [[ -f "$HOME/.p10k.zsh" ]]
    then
        echo "Skipping Powerlevel10k -- already installed."
        not_installed+="Powerlevel10k\n"
        return
    fi

    echo "Installing Powerlevel10k"
    clone_if_missing https://github.com/romkatv/powerlevel10k.git "${theme_dir}"
    if [[ ! -f "$HOME/.p10k.zsh" ]]
    then
        download "${REPO_URL}/zsh/.p10k.zsh" "$HOME/.p10k.zsh"
    fi
    installed+="Powerlevel10k\n"
}

# extension_installed <uuid>
extension_installed()
{
    [[ -d "$HOME/.local/share/gnome-shell/extensions/${1}" ]]
}

# install_extension <uuid> <name> <url>
install_extension()
{
    local uuid="${1}"
    local name="${2}"
    local url="${3}"
    local result

    if extension_installed "${uuid}"
    then
        echo "Skipping ${name} -- already installed."
        not_installed+="Gnome Extension -- ${name}\n"
        return
    fi

    echo "Installing Gnome Extension -- ${name} ${url}"
    # Gnome asks the user for confirmation, so allow plenty of time to answer.
    # Call the shell directly: the org.gnome.Shell.Extensions service exits after 2 idle seconds, even
    # while waiting for the user, and the call fails with "Message recipient disconnected".
    result="$(gdbus call --session \
                --timeout 300 \
                --dest org.gnome.Shell \
                --object-path /org/gnome/Shell \
                --method org.gnome.Shell.Extensions.InstallRemoteExtension \
                "${uuid}" 2>&1)" || true

    if [[ "${result}" != *"'successful'"* ]]
    then
        echo "WARNING: ${name} was not installed: ${result}" >&2
        failed+="Gnome Extension -- ${name}\n"
        return
    fi
    installed+="Gnome Extension -- ${name}\n"
}

install_gnome_extensions()
{
    local uuid
    local burn_my_windows_profile="$HOME/.config/burn-my-windows/profiles/1758807011312850.conf"

    sudo apt-get install -y -q \
            gnome-tweaks \
            gnome-shell-extensions \
            chrome-gnome-shell \
            gir1.2-gtop-2.0 \
            gir1.2-nm-1.0 \
            gir1.2-clutter-1.0 \
            gnome-system-monitor

    # Settings are only applied if missing, so that a rerun completes them without undoing later changes.
    uuid="dash-to-panel@jderose9.github.com"
    install_extension "${uuid}" "Dash to Panel" "https://extensions.gnome.org/extension/1160/dash-to-panel/"
    if extension_installed "${uuid}" && [[ -z "$(dconf read /org/gnome/shell/extensions/dash-to-panel/trans-panel-opacity)" ]]
    then
        dconf write /org/gnome/shell/extensions/dash-to-panel/trans-use-custom-opacity true
        dconf write /org/gnome/shell/extensions/dash-to-panel/trans-panel-opacity 0.4
        dconf write /org/gnome/shell/extensions/dash-to-panel/trans-use-custom-bg false
        dconf write /org/gnome/shell/extensions/dash-to-panel/trans-use-dynamic-opacity false
    fi

    install_extension "system-monitor-next@paradoxxx.zero.gmail.com" "system-monitor-next" "https://extensions.gnome.org/extension/3010/system-monitor-next/"
    install_extension "drive-menu@gnome-shell-extensions.gcampax.github.com" "Removable Drive Menu" "https://extensions.gnome.org/extension/7/removable-drive-menu/"

    uuid="burn-my-windows@schneegans.github.com"
    install_extension "${uuid}" "Burn My Windows" "https://extensions.gnome.org/extension/4679/burn-my-windows/"
    if extension_installed "${uuid}" && [[ ! -f "${burn_my_windows_profile}" ]]
    then
        mkdir -p "$(dirname "${burn_my_windows_profile}")"
        {
            echo "[burn-my-windows-profile]"
            echo "fire-enable-effect=false"
            echo "glitch-enable-effect=true"
            echo "glitch-animation-time=400"
            echo "tv-enable-effect=true"
            echo "tv-glitch-enable-effect=true"
            echo "tv-glitch-animation-time=400"
        } > "${burn_my_windows_profile}"
    fi

    install_extension "arcmenu@arcmenu.com" "ArcMenu" "https://extensions.gnome.org/extension/3628/arcmenu/"
    install_extension "no-overview@fthx" "No overview at start-up" "https://extensions.gnome.org/extension/4099/no-overview/"
    install_extension "CoverflowAltTab@palatis.blogspot.com" "Coverflow Alt-Tab" "https://extensions.gnome.org/extension/97/coverflow-alt-tab/"
}

# Used by Powerlevel10k and Ghostty
install_fonts()
{
    local base_url="https://raw.githubusercontent.com/romkatv/powerlevel10k-media/master"
    local fonts_dir="$HOME/.local/share/fonts"
    local new_fonts=false
    local font
    local fonts=(
        "MesloLGS NF Regular.ttf"
        "MesloLGS NF Bold.ttf"
        "MesloLGS NF Italic.ttf"
        "MesloLGS NF Bold Italic.ttf"
    )

    for font in "${fonts[@]}"
    do
        if [[ ! -f "${fonts_dir}/${font}" ]]
        then
            download "${base_url}/${font// /%20}" "${fonts_dir}/${font}"
            new_fonts=true
        fi
    done

    if [[ "${new_fonts}" = true ]]
    then
        fc-cache -f "${fonts_dir}"
        installed+="MesloLGS NF fonts\n"
    else
        echo "Skipping MesloLGS NF fonts -- already installed."
        not_installed+="MesloLGS NF fonts\n"
    fi
}

install_ghostty()
{
    local app_name="ghostty"
    local config_dir="$HOME/.config/ghostty"

    if command -v "$app_name" &> /dev/null; then
        echo "Skipping Ghostty -- already installed."
        not_installed+="Ghostty\n"
    elif ! apt-cache show ghostty &> /dev/null; then
        echo "WARNING: Ghostty is not available for this Ubuntu release." >&2
        failed+="Ghostty\n"
        return
    else
        echo "Installing Ghostty"
        sudo apt-get install -y -q ghostty
        installed+="Ghostty\n"
    fi

    gsettings set org.gnome.desktop.default-applications.terminal exec 'ghostty'

    # Existing files are kept, they may have been customised.
    if [[ ! -f "${config_dir}/shaders/wisp-cursor.glsl" ]]
    then
        download "${REPO_URL}/ghostty/shaders/wisp-cursor.glsl" "${config_dir}/shaders/wisp-cursor.glsl"
    fi
    if [[ ! -f "${config_dir}/config" ]]
    then
        download "${REPO_URL}/ghostty/config" "${config_dir}/config"
    fi
}

install_vscode()
{
    local app_name="code"
    local fresh_install=false

    if ! command -v "$app_name" &> /dev/null; then
        fresh_install=true
        echo "Installing VSCode"
        sudo apt-get install -y -q gpg apt-transport-https
        wget --no-cache -qO- https://packages.microsoft.com/keys/microsoft.asc | gpg --dearmor > "${TMP_DIR}/microsoft.gpg"
        # Same key location as the "code" package, which takes over the repository configuration once installed.
        sudo install -o root -g root -m 644 "${TMP_DIR}/microsoft.gpg" /usr/share/keyrings/microsoft.gpg
        echo "deb [arch=amd64,arm64,armhf signed-by=/usr/share/keyrings/microsoft.gpg] https://packages.microsoft.com/repos/code stable main" \
            | sudo tee /etc/apt/sources.list.d/vscode.list > /dev/null
        sudo apt-get update -q
        sudo apt-get install -y -q code
    fi

    if [[ "${fresh_install}" = true ]] || [[ -z "$(code --list-extensions)" ]]
    then
        echo "Installing VSCode extensions..."
        download "https://raw.githubusercontent.com/manuelgustavo/vscode-extensions/main/vscode-extensions.sh" "${TMP_DIR}/vscode-extensions.sh"
        sh "${TMP_DIR}/vscode-extensions.sh"
        installed+="VSCode + extensions\n"
    else
        echo "Skipping VSCode -- already installed."
        not_installed+="VSCode + extensions\n"
    fi
}

main()
{
    sudo apt-get update -q
    sudo apt-get install -y -q git wget curl

    install_gnome_extensions
    install_brave
    set_dark_theme
    install_oh_my_zsh
    install_powerlevel10k
    install_fonts
    install_ghostty
    install_vscode

    echo .
    echo .
    echo .
    if [[ -z "${failed}" ]]
    then
        echo "SCRIPT SUCCESS!"
    else
        echo "SCRIPT FINISHED, but some items were not installed."
    fi
    echo .
    echo "-------------------- Summary --------------------"
    if [[ -n "${installed}" ]]
    then
        echo "Installed:"
        printf '%b' "${installed}"
    fi
    echo "-------------------------------------------------"
    if [[ -n "${not_installed}" ]]
    then
        echo "Skipped:"
        printf '%b' "${not_installed}"
    fi
    echo "-------------------------------------------------"
    if [[ -n "${failed}" ]]
    then
        echo "Not installed:"
        printf '%b' "${failed}"
        echo "-------------------------------------------------"
    fi
    echo .
    echo .
    echo "It's recommended to log-off and log-on again!"
}

main "$@"
