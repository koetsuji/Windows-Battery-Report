# Battery Health Dashboard (Windows)

![App icon](screenshots/battery-icon.png)

A simple tool that turns the default Windows battery report into something actually readable.

It generates a clean dashboard in your browser with the key information up front:
- Battery health (%)
- Cycle count (if available)
- Design vs full charge capacity
- A small history chart to see how the battery has aged over time

No install, no setup. Just run it.

---

## Download

👉 [Download the latest version]([https://github.com/koetsuji/Windows-Battery-Report/releases/latest](https://github.com/koetsuji/Windows-Battery-Report/releases/download/v1.0.0/BatteryReport.exe))

---

## Preview

![Dashboard Screenshot](screenshots/dashboard.png)

---

## How to use

1. Download the `.exe`
2. Double click it
3. Your report opens automatically in your browser

That’s it.

---

## Windows warning

Because the app is not signed yet, Windows may show a warning like *“Windows protected your PC”*.

If that happens:

- Click **More info**
- Then click **Run anyway**

The tool is safe, it just runs the built-in Windows `powercfg` command locally and formats the result.

---

## Notes

- Works on Windows 10 and 11
- No internet connection required
- No data is sent anywhere

---

## Source

If you prefer not to run an executable, you can use the PowerShell version from the `src` folder.

---

Built for simplicity.
