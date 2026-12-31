<div align="left">
  <img src="sailor.png" alt="Sailor Logo" width="110" align="left" style="margin-right: 20px;">
  <h1>Sailor <sub><small>(formerly Seafari)</small></sub></h1>
</div>

Sailor is a browser made on top of Waterfox. It follows the Waterfox releases and is fully open-source.  
Sailor replicates the UI and look of Safari and can be recognized as Safari. Can be installed on Linux distros and soon on Windows.  



**Sailor is the default browser of our distro PulsarOS and PearOS!**


> **Seafari is now Sailor.** Same browser, new name and a new logo. Your profiles, bookmarks, passwords and settings are kept:
> updating the old `seafari` package installs `sailor`, and the first start shows a short notice. Close the browser and open it again to see the new logo.

<p align="center">
  <img src="screenshot.png" alt="Sailor, new tab page" width="85%">
</p>

## v7: New name, same features, and some fixes
- Now is called Sailor (because, ehem, Seafari was very similar to Safari and i want to prevent any apple dmca)  
- New accent color and logo  
- New setup
- Keeps all your data, dw!


## Change between being Safari or Firefox :)

**Go now and change your user agent with one click on the button near to extensions button**  

<p align="center">
  <video src="https://hosted.inled.es/cdn/seafari-user-agent-demo.mp4" alt="If you cant see the demo, go to https://hosted.inled.es/asset/seafari-user-agent-demo.mp4" width="85%">
  If you cant see the demo, <a href="https://hosted.inled.es/asset/seafari-user-agent-demo.mp4"> click here</a>
</p>  
<p align="center">
  If you cant see the demo, <a href="https://hosted.inled.es/asset/seafari-user-agent-demo.mp4"> click here</a>
</p>  

## Tor support with one click  
<p align="center">
  <img src="tor.png" alt="Sailor demo" width="55%">
</p>  


##  It's different
You're probably wondering why create a new browser when you can start from Gnome's Epiphany browser. The problem is that Epiphany does not support extensions and is blocked by some search engines.  
Sailor is based on a mainstream browser: Waterfox, which is built on Firefox.  

Waterfox is the browser that gives the user the most freedom, with a wide range of extensions that you probably won't find in the Chrome web store, without Mozilla telemetry or sponsored content.
In addition, Sailor uses Waterfox's built-in blocker, which stops trackers and ads without an extra extension.  

You're probably wondering why one more browser if you can already tune the Firefox UI...
Yes, but Sailor tunes it deeply. We explain it in the next section:

## An innovative way that saves costs and is 100% auditable.  

It all started when I wanted to make my first browser. I tried to tune Brave Browser, but it was impossible without recompiling everything. Until one day I was looking at a typical Firefox page with the image of the fox and I decided to see the html code and where the image of the fox came from. Suddenly, I entered an entire directory containing all the browser settings and assets. When I found out more, I discovered that all of this was inside omni.ja, a kind of zip that packaged the Firefox core and that could be decompressed, modified and recompressed without compiling. It was when I had the idea that everything could be built by an action that downloads the latest base release and automatically composes Sailor.
This way, Sailor is updated with each Waterfox release. And you can audit how everything is created from the source code to the action code.

## Installation

Sailor is distributed with versions compatible with Debian, Fedora, Arch and their respective AMD and ARM architectures. A generic Appimage is also distributed.

On Windows, Sailor ships as a per-user NSIS installer (`Sailor-<version>-windows-x64-setup.exe`). It installs into `%LOCALAPPDATA%\Programs\Seafari`, keeps its own profile in `%APPDATA%\Seafari` and does not require administrator rights. 

The installer also patches the copied Waterfox binary with rcedit (downloaded at build time, run on the target machine) so the taskbar, Alt-Tab and Task Manager show Sailor's icon and name instead of Waterfox's, and the theme draws macOS-style window buttons on the left of the toolbar.

The installer registers Sailor as a browser candidate (`SailorHTML`/`SailorURL` ProgIDs plus `RegisteredApplications` capabilities), adds it to "Open with", and offers to open Windows Settings so it can be chosen as the default browser. Windows 10/11 forbid changing the default silently, so Sailor registers itself and opens Windows Settings. Uninstalling removes those registry entries but keeps the user profile.

## Changelog    

### v5  
- New base: Waterfox instead of Firefox, with its own tracker and ad blocker  
- Startpage is the default search engine, and Waterfox search partner ads are off  
- No Waterfox welcome screens, theme controls or artworks; the Nova style gets the Sailor theme on top  
- Multiple profiles: the theme, the settings and the new tab page apply to every profile, and profiles live in `~/.seafari` / `%APPDATA%\Seafari`  
- Tor support is kept  
- Now Sailor uses Waterfox as base: no Mozilla ads/tracking/weird things
- New! Profiles.
- Dynamic wallpaper (changes every refresh)
- RSS feed on NTP and browser
- A lot of new possibilities
- UI improvements
- Important fixes for the Windows beta.
- Startpage as default search engine and you can choose a lot more! (Google included, but not as default :)  


### v3  
- Dual user agent support: can be Safari 18 of macosX or Firefox 158 of Linux. Websites see this as real, implemented at the core  
- No Firefox fox :)  
- Tab Overview + Contextual Menu + NTP improvements  
- Firefox Addons as Sailor App Store  

### v2.8.*  

- Icons now change color automatically to provide contrast.
- Dropdown of suggestions with contrast

### v2.7.*  
- Now the top toolbox is automatically hidden when scrolling a page and reappears in the same way.
- Added support for background videos in NTP
- Correct link handling
### v2.5.*
- New unified pills for button groups, like in Safari
- uBlock Origin button next to the Firefox button
- New Safari-like NewTabPage  

## Security updates  
Sailor follows the Waterfox release cycle: each Waterfox release brings the security fixes from its Firefox base, and Sailor is rebuilt on top of it. Waterfox publishes a new release about every one or two weeks, so Sailor is not rebuilt every day.

## Development & Building

### Build Dependencies

The build script creates native packages (`.deb`, `.pkg.tar.zst`, `.rpm`) and a portable `.AppImage`. Ensure the required tools are installed:

| Tool | Purpose |
| :--- | :--- |
| `wget` | Download base Waterfox archive and extensions |
| `tar` / `bzip2` | Extraction of the Waterfox base package |
| `unzip` / `zip` | Patching `omni.ja` archives |
| `python3` | Patching search engines and binary strings |
| `dpkg-deb` (`dpkg`) | Building `.deb` Debian/Ubuntu packages |
| `bsdtar` (`libarchive`) | Packaging `.pkg.tar.zst` Arch Linux packages |
| `zstd` | Compressing `.pkg.tar.zst` packages |
| `rpmbuild` (`rpm-tools`) | Building `.rpm` Fedora/openSUSE packages |

#### Installing Dependencies

* **Arch Linux / Pulsar OS / Manjaro:**
  ```bash
  sudo pacman -S --needed wget tar xz unzip zip python dpkg rpm-tools libarchive zstd
  ```

* **Debian / Ubuntu / Linux Mint:**
  ```bash
  sudo apt update && sudo apt install -y wget tar xz-utils unzip zip python3 dpkg-dev rpm libarchive-tools zstd
  ```

* **Fedora / RHEL / AlmaLinux:**
  ```bash
  sudo dnf install -y wget tar xz unzip zip python3 dpkg rpm-build bsdtar zstd
  ```

---

### Building Sailor Locally

1. Clone the repository:
   ```bash
   git clone https://github.com/InledGroup/seafari.git
   cd seafari
   ```

2. Run the build script:
   ```bash
   ./build_sailor.sh --version 2.8.0 --arch amd64
   ```
   * *Optional flags:*
     * `--skip-rpm`: Skip RPM packaging to build faster.
     * `--safari-ua`: Enable Safari user-agent override.
     * `--os windows`: Build the Windows installer instead of the Linux packages.

   For Windows (requires `p7zip` and, for the installer, `nsis` plus `imagemagick`):
   ```bash
   ./build_sailor.sh --version 2.8.0 --os windows amd64
   ```
   Waterfox publishes its Windows build as an installer, so the build extracts the
   official `Waterfox Setup <version>.exe` (a 7-Zip SFX) and patches its `core/`
   tree with the same theme, extensions and `sailor.cfg` used on Linux.

3. Clean your system of unwanted old configs (**IMPORTANT** when testing UI changes):
   ```bash
   rm -rf ~/.seafari
   ```

4. Run the generated AppImage:
   ```bash
   ./Sailor-x86_64.AppImage
   ```
## Auto publish system  
Write [RELEASE] on commit for acumulative release.  

## TIPS:  
### Devtools for full UI:  
Go to `about:config` and set to true:
- devtools.chrome.enabled
- devtools.debugger.remote-enabled  
Then, press **Ctrl+Shift+Alt+I**

## License and acknowledgment

Sailor is distributed under the same terms as Waterfox (MPL-2.0).  
The code made by Inled is licensed under [MIT-INLED](https://license.inled.es) 
The base theme is based on [Vinceliuice/MacTahoe GTK Theme](https://github.com/vinceliuice/MacTahoe-gtk-theme/tree/main/other/firefox) (with a lot of changes)  

## Legal  
Sailor is a product of Inled Group, which is not affiliated with Mozilla, BrowserWorks or Apple.
If you'd like to integrate Sailor into your distribution, we would greatly appreciate it, and it would be even better if you mentioned us.
Feel free to contact us with any questions. We welcome pull requests and issues.

## Contribute!  
Contributions and issues are welcome! You will become a contributor and we will give you appropriate credit for each post. Read more at [https://help.inled.es/help/contribute-to-inled-projects/](https://help.inled.es/help/contribute-to-inled-projects/)  

## AI  
Made by:
- Freebuff free AI
- v5 by Claude Sonnet 5.5
- The human :)

All tested an reviewed, and Windows edition is in beta stage.  

---
v2.6
