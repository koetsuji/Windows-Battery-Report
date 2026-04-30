$ErrorActionPreference = "Stop"

$username = $env:USERNAME
$now = Get-Date
$timestamp = $now.ToString("yyyy-MM-dd_HH-mm-ss")
$prettyDate = $now.ToString("dddd, dd MMMM yyyy")
$prettyTime = $now.ToString("HH:mm")

$BaseDir = Join-Path ([Environment]::GetFolderPath("MyDocuments")) "BatteryHealthReports"
New-Item -ItemType Directory -Force -Path $BaseDir | Out-Null

$OriginalReport = Join-Path $BaseDir "battery-report-original-$timestamp.html"
$ModernReport   = Join-Path $BaseDir "battery-dashboard-modern-$timestamp.html"

powercfg /batteryreport /output "$OriginalReport" | Out-Null
Start-Sleep -Milliseconds 500

$html = Get-Content $OriginalReport -Raw

function Strip-Html {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return "" }

    $clean = $Text -replace "<br\s*/?>", " "
    $clean = $clean -replace "<.*?>", " "
    $clean = [System.Net.WebUtility]::HtmlDecode($clean)
    $clean = $clean -replace "\s+", " "
    return $clean.Trim()
}

function Get-ReportValue {
    param([string]$Html, [string]$Label)

    $rows = [regex]::Matches($Html, "(?is)<tr[^>]*>(.*?)</tr>")

    foreach ($row in $rows) {
        $cells = [regex]::Matches($row.Groups[1].Value, "(?is)<t[dh][^>]*>(.*?)</t[dh]>")

        if ($cells.Count -ge 2) {
            $first = Strip-Html $cells[0].Groups[1].Value
            if ($first -eq $Label) {
                return Strip-Html $cells[1].Groups[1].Value
            }
        }
    }

    return "N/A"
}

function Extract-mWh {
    param([string]$Text)

    if ($Text -match "([\d\s,\.]+)\s*mWh") {
        $number = $matches[1] -replace "\s", "" -replace ",", ""
        return [double]$number
    }

    return $null
}

function Format-Capacity {
    param([Nullable[Double]]$Value)
    if ($null -eq $Value) { return "N/A" }
    return ("{0:N0} mWh" -f $Value)
}

function Get-SectionHtml {
    param([string]$Html, [string]$SectionTitle)

    $pattern = "(?is)<h2[^>]*>\s*$([regex]::Escape($SectionTitle))\s*</h2>(.*?)(?=<h2[^>]*>|</body>)"
    $match = [regex]::Match($Html, $pattern)

    if ($match.Success) {
        return $match.Groups[1].Value
    }

    return ""
}

function Get-CapacityHistoryJson {
    param([string]$Html)

    $section = Get-SectionHtml $Html "Battery capacity history"
    if ([string]::IsNullOrWhiteSpace($section)) { return "[]" }

    $rows = [regex]::Matches($section, "(?is)<tr[^>]*>(.*?)</tr>")
    $items = @()

    foreach ($row in $rows) {
        $cells = [regex]::Matches($row.Groups[1].Value, "(?is)<t[dh][^>]*>(.*?)</t[dh]>")
        if ($cells.Count -ge 3) {
            $period = Strip-Html $cells[0].Groups[1].Value
            $fullRaw = Strip-Html $cells[1].Groups[1].Value
            $designRaw = Strip-Html $cells[2].Groups[1].Value

            $full = Extract-mWh $fullRaw
            $design = Extract-mWh $designRaw

            if ($period -ne "PERIOD" -and $null -ne $full -and $null -ne $design -and $design -gt 0) {
                $health = [math]::Round(($full / $design) * 100, 1)
                if ($health -gt 100) { $health = 100 }

                $items += [PSCustomObject]@{
                    period = $period
                    full = [math]::Round($full, 0)
                    design = [math]::Round($design, 0)
                    health = $health
                }
            }
        }
    }

    return ($items | ConvertTo-Json -Compress)
}

$computerName       = Get-ReportValue $html "COMPUTER NAME"
$systemProduct      = Get-ReportValue $html "SYSTEM PRODUCT NAME"
$bios               = Get-ReportValue $html "BIOS"
$reportTime         = Get-ReportValue $html "REPORT TIME"
$designCapacityRaw  = Get-ReportValue $html "DESIGN CAPACITY"
$fullCapacityRaw    = Get-ReportValue $html "FULL CHARGE CAPACITY"
$cycleCountRaw      = Get-ReportValue $html "CYCLE COUNT"

$designValue = Extract-mWh $designCapacityRaw
$fullValue   = Extract-mWh $fullCapacityRaw

$designCapacity = Format-Capacity $designValue
$fullCapacity   = Format-Capacity $fullValue

if ($null -ne $designValue -and $null -ne $fullValue -and $designValue -gt 0) {
    $healthPercentRaw = [math]::Round(($fullValue / $designValue) * 100, 1)
    $healthPercent = $healthPercentRaw
    if ($healthPercent -gt 100) { $healthPercent = 100 }
    $lostCapacity = Format-Capacity ($designValue - $fullValue)
} else {
    $healthPercent = "N/A"
    $lostCapacity = "N/A"
}

if ($cycleCountRaw -eq "-" -or [string]::IsNullOrWhiteSpace($cycleCountRaw) -or $cycleCountRaw -eq "N/A") {
    $cycleCount = "Not reported"
} else {
    $cycleCount = $cycleCountRaw
}

$healthText = "Unknown"
$healthClass = "unknown"

if ($healthPercent -ne "N/A") {
    if ($healthPercent -ge 90) {
        $healthText = "Excellent"
        $healthClass = "excellent"
    } elseif ($healthPercent -ge 80) {
        $healthText = "Good"
        $healthClass = "good"
    } elseif ($healthPercent -ge 70) {
        $healthText = "Fair"
        $healthClass = "fair"
    } else {
        $healthText = "Poor"
        $healthClass = "poor"
    }
}

$capacityHistoryJson = Get-CapacityHistoryJson $html

$bodyMatch = [regex]::Match($html, "(?is)<body[^>]*>(.*?)</body>")
if ($bodyMatch.Success) {
    $originalBody = $bodyMatch.Groups[1].Value
} else {
    $originalBody = $html
}

$modernHtml = @"
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<title>Battery Health Dashboard - $prettyDate $prettyTime</title>
<link rel="icon" href='data:image/svg+xml,<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><rect x="8" y="18" width="44" height="28" rx="8" fill="%231d1d1f"/><rect x="53" y="27" width="5" height="10" rx="2" fill="%231d1d1f"/><rect x="14" y="24" width="27" height="16" rx="4" fill="%2334c759"/></svg>'>
<style>
    * { box-sizing: border-box; }

    body {
        margin: 0;
        min-height: 100vh;
        font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Arial, sans-serif;
        background: linear-gradient(135deg, #f5f5f7, #e8ebf0);
        color: #1d1d1f;
        padding: 46px;
    }

    .container {
        max-width: 1220px;
        margin: auto;
    }

    .hero, .panel {
        background: rgba(255,255,255,0.78);
        backdrop-filter: blur(30px);
        -webkit-backdrop-filter: blur(30px);
        border: 1px solid rgba(255,255,255,0.95);
        border-radius: 36px;
        padding: 38px;
        box-shadow: 0 28px 80px rgba(0,0,0,0.10);
        margin-bottom: 26px;
    }

    h1 {
        margin: 0;
        font-size: 44px;
        letter-spacing: -1.5px;
        font-weight: 800;
    }

    .subtitle {
        margin-top: 12px;
        color: #6e6e73;
        font-size: 15px;
        display: flex;
        gap: 14px;
        flex-wrap: wrap;
        align-items: center;
    }

    .pill {
        background: rgba(255,255,255,0.72);
        border: 1px solid rgba(0,0,0,0.06);
        border-radius: 999px;
        padding: 8px 13px;
        box-shadow: 0 8px 20px rgba(0,0,0,0.04);
    }

    .grid {
        display: grid;
        grid-template-columns: repeat(4, 1fr);
        gap: 18px;
        margin-top: 30px;
    }

    .card {
        background: rgba(255,255,255,0.88);
        border: 1px solid rgba(255,255,255,0.95);
        border-radius: 28px;
        padding: 26px;
        box-shadow: 0 18px 48px rgba(0,0,0,0.07);
        min-height: 170px;
    }

    .label {
        color: #86868b;
        font-size: 12px;
        text-transform: uppercase;
        letter-spacing: 1.2px;
        font-weight: 800;
        margin-bottom: 14px;
    }

    .value {
        font-size: 30px;
        font-weight: 800;
        letter-spacing: -0.7px;
        word-break: break-word;
    }

    .big {
        font-size: 58px;
        letter-spacing: -2px;
    }

    .small {
        margin-top: 10px;
        color: #6e6e73;
        font-size: 14px;
        line-height: 1.35;
    }

    .cycle {
        background: linear-gradient(145deg, #171923, #343846);
        color: white;
        border: none;
    }

    .cycle .label { color: #d8d8df; }
    .cycle .small { color: #c4c4cc; }

    .health.excellent { background: linear-gradient(145deg, #ecfdf5, #ffffff); }
    .health.good      { background: linear-gradient(145deg, #f0fdf4, #ffffff); }
    .health.fair      { background: linear-gradient(145deg, #fffbeb, #ffffff); }
    .health.poor      { background: linear-gradient(145deg, #fef2f2, #ffffff); }
    .health.unknown   { background: linear-gradient(145deg, #f3f4f6, #ffffff); }

    .info {
        margin-top: 18px;
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(260px, 1fr));
        gap: 14px;
    }

    .info-item {
        background: rgba(255,255,255,0.68);
        border: 1px solid rgba(255,255,255,0.92);
        border-radius: 22px;
        padding: 18px 20px;
        color: #3a3a3c;
        box-shadow: 0 12px 32px rgba(0,0,0,0.05);
    }

    .info-item strong { color: #1d1d1f; }

    .section-title {
        margin: 0 0 8px;
        font-size: 28px;
        font-weight: 800;
        letter-spacing: -0.8px;
    }

    .section-subtitle {
        color: #6e6e73;
        font-size: 14px;
        margin-bottom: 18px;
    }

    .chart-wrap {
        height: 330px;
        margin-top: 18px;
        background: rgba(255,255,255,0.68);
        border-radius: 26px;
        padding: 22px;
        border: 1px solid rgba(255,255,255,0.95);
    }

    #healthChart {
        width: 100%;
        height: 100%;
        display: block;
    }

    .original-title {
        margin: 34px 0 16px;
        font-size: 28px;
        font-weight: 800;
        letter-spacing: -0.8px;
    }

    .original-report {
        background: rgba(255,255,255,0.82);
        border: 1px solid rgba(255,255,255,0.95);
        border-radius: 32px;
        padding: 34px;
        box-shadow: 0 20px 60px rgba(0,0,0,0.08);
        overflow-x: auto;
    }

    .original-report h1 { display: none; }

    .original-report h2 {
        margin-top: 34px;
        padding-top: 22px;
        border-top: 1px solid #e5e7eb;
        font-size: 24px;
        letter-spacing: -0.5px;
        color: #1d1d1f;
    }

    .original-report h3 { color: #3a3a3c; }

    .original-report table {
        width: 100%;
        border-collapse: separate;
        border-spacing: 0;
        margin: 16px 0 28px;
        overflow: hidden;
        border-radius: 18px;
        background: white;
        box-shadow: 0 8px 24px rgba(0,0,0,0.045);
    }

    .original-report th {
        background: #f5f5f7;
        color: #555;
        font-weight: 800;
        text-align: left;
    }

    .original-report td,
    .original-report th {
        padding: 12px 14px;
        border-bottom: 1px solid #eceff3;
        font-size: 14px;
    }

    .original-report tr:last-child td { border-bottom: none; }
    .original-report td { color: #2b2b2f; }

    .original-report svg,
    .original-report canvas {
        display: none !important;
    }

    .footer {
        margin-top: 24px;
        color: #86868b;
        font-size: 13px;
        line-height: 1.6;
    }

    a {
        color: #2563eb;
        text-decoration: none;
    }

    a:hover { text-decoration: underline; }

    @media (max-width: 1000px) {
        .grid { grid-template-columns: repeat(2, 1fr); }
    }

    @media (max-width: 650px) {
        body { padding: 22px; }
        .grid { grid-template-columns: 1fr; }
        h1 { font-size: 34px; }
    }
</style>
</head>
<body>
<div class="container">

    <div class="hero">
        <h1>Battery Health Dashboard</h1>
        <div class="subtitle">
            <span class="pill">📅 $prettyDate</span>
            <span class="pill">🕒 $prettyTime</span>
            <span class="pill">👤 $username</span>
        </div>

        <div class="grid">
            <div class="card health $healthClass">
                <div class="label">Battery Health</div>
                <div class="value big">$healthPercent%</div>
                <div class="small">$healthText - calculated from full charge capacity vs design capacity</div>
            </div>

            <div class="card cycle">
                <div class="label">Cycle Count</div>
                <div class="value big">$cycleCount</div>
                <div class="small">Important wear indicator, when reported by firmware</div>
            </div>

            <div class="card">
                <div class="label">Design Capacity</div>
                <div class="value">$designCapacity</div>
                <div class="small">Original theoretical battery capacity</div>
            </div>

            <div class="card">
                <div class="label">Full Charge Capacity</div>
                <div class="value">$fullCapacity</div>
                <div class="small">Current maximum usable capacity</div>
            </div>
        </div>

        <div class="info">
            <div class="info-item"><strong>Lost capacity:</strong> $lostCapacity</div>
            <div class="info-item"><strong>Computer:</strong> $computerName</div>
            <div class="info-item"><strong>Model:</strong> $systemProduct</div>
            <div class="info-item"><strong>BIOS:</strong> $bios</div>
            <div class="info-item"><strong>Windows report time:</strong> $reportTime</div>
        </div>
    </div>

    <div class="panel">
        <div class="section-title">Battery Health History</div>
        <div class="section-subtitle">Each point represents a Windows capacity-history period. The line shows battery health as: full charge capacity / design capacity.</div>
        <div class="chart-wrap">
            <svg id="healthChart" viewBox="0 0 1000 330" preserveAspectRatio="none"></svg>
        </div>
    </div>

    <div class="original-title">Full Windows Battery Report</div>

    <div class="original-report" id="originalReport">
        $originalBody
    </div>

    <div class="footer">
        Files saved in:<br>
        $BaseDir<br><br>
        Original Windows report:<br>
        <a href="$OriginalReport">$OriginalReport</a>
    </div>

</div>

<script>
const capacityHistory = $capacityHistoryJson;

function removeSectionsByTitle(titles) {
    const report = document.getElementById("originalReport");
    const h2s = Array.from(report.querySelectorAll("h2"));

    h2s.forEach(h2 => {
        const title = h2.textContent.trim().toLowerCase();

        if (titles.map(x => x.toLowerCase()).includes(title)) {
            let current = h2;
            const nodesToRemove = [current];

            while (current.nextElementSibling && current.nextElementSibling.tagName.toLowerCase() !== "h2") {
                current = current.nextElementSibling;
                nodesToRemove.push(current);
            }

            nodesToRemove.forEach(n => n.remove());
        }
    });
}

function limitRecentUsageRows(maxRows) {
    const report = document.getElementById("originalReport");
    const h2s = Array.from(report.querySelectorAll("h2"));
    const recent = h2s.find(h => h.textContent.trim().toLowerCase() === "recent usage");

    if (!recent) return;

    let current = recent.nextElementSibling;

    while (current && current.tagName.toLowerCase() !== "h2") {
        if (current.tagName.toLowerCase() === "table") {
            const rows = Array.from(current.querySelectorAll("tr"));
            const bodyRows = rows.slice(1);

            bodyRows.forEach((row, index) => {
                if (index >= maxRows) row.remove();
            });

            break;
        }

        current = current.nextElementSibling;
    }
}

function cleanBatteryUsageBlankSpace() {
    const report = document.getElementById("originalReport");
    const h2s = Array.from(report.querySelectorAll("h2"));
    const batteryUsage = h2s.find(h => h.textContent.trim().toLowerCase() === "battery usage");

    if (!batteryUsage) return;

    let current = batteryUsage.nextElementSibling;

    while (current && current.tagName.toLowerCase() !== "h2") {
        const next = current.nextElementSibling;

        if (
            current.tagName.toLowerCase() === "svg" ||
            current.tagName.toLowerCase() === "canvas" ||
            current.className.toString().toLowerCase().includes("chart")
        ) {
            current.remove();
        }

        current = next;
    }
}

function drawHealthChart(data) {
    const svg = document.getElementById("healthChart");
    svg.innerHTML = "";

    if (!data || data.length < 2) {
        svg.innerHTML = '<text x="30" y="165" font-size="22" fill="#86868b">Not enough battery history data yet.</text>';
        return;
    }

    const clean = data.slice(-20);
    const w = 1000;
    const h = 330;
    const padX = 58;
    const padY = 42;

    const min = 0;
    const max = 100;

    const points = clean.map((d, i) => {
        const health = Math.min(100, Math.max(0, Number(d.health)));
        const x = padX + (i * (w - padX * 2) / (clean.length - 1));
        const y = h - padY - ((health - min) / (max - min)) * (h - padY * 2);
        return { x, y, d: {...d, health} };
    });

    const line = points.map(p => p.x + "," + p.y).join(" ");

    [100, 75, 50, 25, 0].forEach(value => {
        const y = h - padY - ((value - min) / (max - min)) * (h - padY * 2);
        svg.innerHTML += '<line x1="' + padX + '" y1="' + y + '" x2="' + (w - padX) + '" y2="' + y + '" stroke="#e5e7eb" stroke-width="1"/>';
        svg.innerHTML += '<text x="12" y="' + (y + 5) + '" font-size="14" fill="#86868b">' + value + '%</text>';
    });

    svg.innerHTML += '<polyline points="' + line + '" fill="none" stroke="#1d1d1f" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"/>';

    points.forEach(p => {
        svg.innerHTML += '<circle cx="' + p.x + '" cy="' + p.y + '" r="7" fill="#1d1d1f"/>';
    });

    const last = points[points.length - 1];
    svg.innerHTML += '<text x="' + (last.x - 65) + '" y="' + (last.y - 18) + '" font-size="18" font-weight="700" fill="#1d1d1f">' + last.d.health + '%</text>';

    svg.innerHTML += '<text x="' + padX + '" y="316" font-size="13" fill="#86868b">Oldest shown: ' + clean[0].period + '</text>';
    svg.innerHTML += '<text x="' + (w - padX - 230) + '" y="316" font-size="13" fill="#86868b">Newest shown: ' + clean[clean.length - 1].period + '</text>';
}

removeSectionsByTitle([
    "Usage history",
    "Battery capacity history",
    "Battery life estimates"
]);

limitRecentUsageRows(10);
cleanBatteryUsageBlankSpace();
drawHealthChart(capacityHistory);
</script>
</body>
</html>
"@

Set-Content -Path $ModernReport -Value $modernHtml -Encoding UTF8
Start-Process $ModernReport