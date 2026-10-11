# caffeinate-gui

A tiny macOS menu bar app for [`caffeinate`](https://ss64.com/mac/caffeinate.html). Pick how long, pick what stays awake, done.

<img src="screenshot.png" width="270" alt="The Caffeinate panel, open from the menu bar">

- One click to stay awake for 15m, 30m, 1h, 2h, 4h, or until you stop it
- Custom durations like `45m`, `1h30` or `90`
- A switch for each `caffeinate` flag: display `-d`, idle `-i`, system `-s`, disk `-m`
- Optional countdown in the menu bar
- One Swift file, no dependencies

## Install

Requires macOS 14 or later and Xcode 16 or later.

```sh
git clone https://github.com/omi0/caffeinate-gui.git
cd caffeinate-gui
./build.sh
```

This builds `Caffeinate.app`, copies it to `~/Applications` and opens it. Tick **Open at login** in the panel to keep it around after a restart.

## How it works

The app runs `/usr/bin/caffeinate` with the flags you've switched on, for example:

```sh
caffeinate -dis -t 1800 -w <app pid>
```

`-w` makes `caffeinate` exit together with the app, so quitting it always lets your Mac sleep again. Changing a switch mid-session restarts `caffeinate` with the time that's left.

To see what's keeping your Mac awake, run `pmset -g assertions`.

## License

[MIT](LICENSE)
