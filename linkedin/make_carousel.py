# make_carousel.py
# Builds the LinkedIn carousel (a PDF: LinkedIn shows each PDF page as one
# swipeable slide) from the project's findings.
#
# How it works:
#   1. Python writes one HTML file with 10 slides, each 1080 x 1350 px (4:5,
#      the size LinkedIn shows largest in the feed).
#   2. Microsoft Edge, running "headless" (no window), prints that HTML to PDF.
#
# The "smooth transition" trick: the background is ONE long panorama
# (10 slides wide) with a continuous colour gradient, flowing wave lines and
# glows placed ON the slide borders. Each slide shows its own 1080 px window of
# that panorama, so when you swipe, the shapes continue from one slide into
# the next instead of jumping.
#
# Charts are drawn as SVG by the small functions below, so they stay sharp at
# any zoom. All numbers come from the SQL output (exports/summary_*.csv and
# the queries in docs/BUILD_REPORT.md).
#
# Run:  py -3.13 linkedin/make_carousel.py

import subprocess
from pathlib import Path

HERE = Path(__file__).resolve().parent
W, H = 1080, 1350            # one slide, in px
N = 10                       # number of slides
PANO = W * N                 # width of the whole background panorama

# Colours. BLUE and ORANGE were checked with the dataviz palette validator
# against the dark background (contrast, colour-blind separation: all pass).
BLUE, ORANGE = "#338ced", "#e76624"
INK, INK_2 = "#f4f6fb", "#aab4c8"          # primary / secondary text
GRID = "rgba(255,255,255,0.12)"

# Background colour at each slide border (11 stops for 10 slides): dark
# navy -> indigo -> teal -> plum and back, so neighbouring slides blend.
STOPS = ["#0b1530", "#15154a", "#0e2a52", "#0a3340", "#1d1543", "#2a1235",
         "#1a1f4d", "#0b2c45", "#102a3d", "#151a40", "#0b1530"]


# ---------------------------------------------------------------------------
# Background panorama (identical in every slide, shifted left by i * W)
# ---------------------------------------------------------------------------
def panorama_svg() -> str:
    """One SVG, 10 slides wide: soft glows on the borders + two wave lines."""
    glows = []
    for k in range(N + 1):
        # Glows sit exactly on slide borders (x = k * W), half on each side,
        # alternating top / bottom and blue / orange, to carry the eye across.
        cy = 230 if k % 2 == 0 else 1120
        colour = "glowBlue" if k % 2 == 0 else "glowOrange"
        glows.append(f'<circle cx="{k * W}" cy="{cy}" r="430" fill="url(#{colour})"/>')

    def wave(y0: float, amp: float, phase: float) -> str:
        # A smooth sine-like curve across the whole panorama, built from
        # cubic Bezier segments (one per half slide).
        step = W / 2
        d = f"M 0 {y0}"
        for s in range(N * 2):
            x1 = s * step
            up = -amp if (s + phase) % 2 == 0 else amp
            d += f" C {x1 + step * 0.4} {y0 + up}, {x1 + step * 0.6} {y0 + up}, {x1 + step} {y0}"
        return d

    return f"""
<svg class="pano-svg" width="{PANO}" height="{H}" viewBox="0 0 {PANO} {H}"
     xmlns="http://www.w3.org/2000/svg" aria-hidden="true">
  <defs>
    <radialGradient id="glowBlue">
      <stop offset="0" stop-color="{BLUE}" stop-opacity="0.30"/>
      <stop offset="1" stop-color="{BLUE}" stop-opacity="0"/>
    </radialGradient>
    <radialGradient id="glowOrange">
      <stop offset="0" stop-color="{ORANGE}" stop-opacity="0.22"/>
      <stop offset="1" stop-color="{ORANGE}" stop-opacity="0"/>
    </radialGradient>
    <linearGradient id="waveInk" x1="0" x2="1">
      <stop offset="0" stop-color="{BLUE}"/>
      <stop offset="0.5" stop-color="{ORANGE}"/>
      <stop offset="1" stop-color="{BLUE}"/>
    </linearGradient>
  </defs>
  {''.join(glows)}
  <!-- Waves sit in the bottom strip, below the content area (content ends
       160 px from the bottom), so they never run behind text. -->
  <path d="{wave(1290, 40, 0)}" fill="none" stroke="url(#waveInk)" stroke-width="70" opacity="0.07"/>
  <path d="{wave(1290, 40, 0)}" fill="none" stroke="url(#waveInk)" stroke-width="3" opacity="0.55"/>
  <path d="{wave(1305, 28, 1)}" fill="none" stroke="url(#waveInk)" stroke-width="2" opacity="0.30"/>
</svg>"""


PANO_SVG = panorama_svg()
PANO_GRADIENT = "linear-gradient(90deg, " + ", ".join(
    f"{c} {i * 100 / N:.2f}%" for i, c in enumerate(STOPS)) + ")"


# ---------------------------------------------------------------------------
# Charts (SVG). Thin marks, rounded data-end, values written on the bars,
# because a static image has no hover tooltips.
# ---------------------------------------------------------------------------
def bar_path(x: float, y: float, w: float, h: float, r: float = 6) -> str:
    """Bar anchored at the baseline (square left), rounded at the data end."""
    r = min(r, w / 2, h / 2)
    return (f"M{x},{y} H{x + w - r} Q{x + w},{y} {x + w},{y + r} "
            f"V{y + h - r} Q{x + w},{y + h} {x + w - r},{y + h} H{x} Z")


def hbar_chart(rows, vmax, fmt, label_w=330, width=900, bar_h=46, gap=22):
    """Horizontal bars. rows = [(label, value, highlighted?)]."""
    plot_w = width - label_w - 170          # leave room for the value text
    height = len(rows) * (bar_h + gap)
    out = [f'<svg width="{width}" height="{height}" viewBox="0 0 {width} {height}">']
    for i, (label, value, hl) in enumerate(rows):
        y = i * (bar_h + gap)
        w = max(4, plot_w * value / vmax)
        colour = ORANGE if hl else BLUE
        weight = 700 if hl else 400
        out.append(
            f'<text x="{label_w - 20}" y="{y + bar_h / 2}" text-anchor="end" '
            f'dominant-baseline="central" class="lab" font-weight="{weight}">{label}</text>'
            f'<path d="{bar_path(label_w, y, w, bar_h)}" fill="{colour}"/>'
            f'<text x="{label_w + w + 14}" y="{y + bar_h / 2}" dominant-baseline="central" '
            f'class="val" font-weight="{weight}">{fmt(value)}</text>')
    # Baseline: one recessive vertical line where the bars start.
    out.append(f'<line x1="{label_w}" x2="{label_w}" y1="-8" y2="{height - gap + 8}" '
               f'stroke="rgba(255,255,255,0.35)" stroke-width="2"/>')
    out.append("</svg>")
    return "".join(out)


def line_chart(points, width=900, height=470, ymin=80, ymax=120):
    """Monthly line with gridlines; only the first and last points labelled."""
    left, right, top, bottom = 70, 30, 30, 60
    pw, ph = width - left - right, height - top - bottom
    xs = [left + pw * i / (len(points) - 1) for i in range(len(points))]
    ys = [top + ph * (1 - (v - ymin) / (ymax - ymin)) for _, v in points]
    out = [f'<svg width="{width}" height="{height}" viewBox="0 0 {width} {height}">']
    for tick in range(ymin, ymax + 1, 10):                     # recessive grid
        y = top + ph * (1 - (tick - ymin) / (ymax - ymin))
        out.append(f'<line x1="{left}" x2="{width - right}" y1="{y}" y2="{y}" stroke="{GRID}" stroke-width="1.5"/>'
                   f'<text x="{left - 14}" y="{y}" text-anchor="end" dominant-baseline="central" class="tick">{tick}</text>')
    for i, (label, _) in enumerate(points):                    # month labels
        if i % 2 == 0:
            out.append(f'<text x="{xs[i]}" y="{height - 18}" text-anchor="middle" class="tick">{label}</text>')
    d = "M" + " L".join(f"{x:.1f},{y:.1f}" for x, y in zip(xs, ys))
    out.append(f'<path d="{d}" fill="none" stroke="{BLUE}" stroke-width="5" '
               f'stroke-linejoin="round" stroke-linecap="round"/>')
    # Start and end markers + labels (selective labels, not every point).
    for i, anchor, dx in ((0, "start", 16), (len(points) - 1, "end", -16)):
        colour = ORANGE if i else BLUE
        out.append(f'<circle cx="{xs[i]}" cy="{ys[i]}" r="10" fill="{colour}" stroke="#0b1530" stroke-width="3"/>'
                   f'<text x="{xs[i] + dx}" y="{ys[i] - 26}" text-anchor="{anchor}" class="val" '
                   f'font-weight="700">{points[i][1]:.0f} / day</text>')
    out.append("</svg>")
    return "".join(out)


def dumbbell_chart(rows, width=900, vmax=5.0):
    """Two values per row: all companies (blue) vs without TClub (orange)."""
    label_w, right, row_h = 290, 40, 80
    pw = width - label_w - right
    height = len(rows) * row_h + 50
    x = lambda v: label_w + pw * v / vmax
    # viewBox starts at y = -40: headroom for the value label above row 1.
    out = [f'<svg width="{width}" height="{height + 40}" viewBox="0 -40 {width} {height + 40}">']
    for tick in range(0, int(vmax) + 1):                       # grid + axis
        out.append(f'<line x1="{x(tick)}" x2="{x(tick)}" y1="0" y2="{height - 50}" stroke="{GRID}" stroke-width="1.5"/>'
                   f'<text x="{x(tick)}" y="{height - 14}" text-anchor="middle" class="tick">{tick}%</text>')
    for i, (label, all_v, ex_v, hl) in enumerate(rows):
        y = i * row_h + row_h / 2
        weight = 700 if hl else 400
        out.append(
            f'<text x="{label_w - 24}" y="{y}" text-anchor="end" dominant-baseline="central" '
            f'class="lab" font-weight="{weight}">{label}</text>'
            f'<line x1="{x(ex_v)}" x2="{x(all_v)}" y1="{y}" y2="{y}" stroke="rgba(255,255,255,0.45)" stroke-width="4"/>'
            f'<circle cx="{x(all_v)}" cy="{y}" r="13" fill="{BLUE}" stroke="#0b1530" stroke-width="3"/>'
            f'<circle cx="{x(ex_v)}" cy="{y}" r="13" fill="{ORANGE}" stroke="#0b1530" stroke-width="3"/>')
        if abs(all_v - ex_v) >= 0.4:       # label only where the gap is visible
            out.append(f'<text x="{x(all_v) + 24}" y="{y}" dominant-baseline="central" class="val">{all_v:.1f}%</text>'
                       f'<text x="{x(ex_v)}" y="{y - 32}" text-anchor="middle" class="val" fill="{ORANGE}">{ex_v:.1f}%</text>')
    out.append("</svg>")
    return "".join(out)


# ---------------------------------------------------------------------------
# Slide content
# ---------------------------------------------------------------------------
pct1 = lambda v: f"{v:.1f}%"
legend_dumbbell = (f'<div class="legend"><span><i style="background:{BLUE}"></i>All companies</span>'
                   f'<span><i style="background:{ORANGE}"></i>Without TClub</span></div>')

slides = [
    # 1. Cover
    """<div class="kicker">Data project · December 2026</div>
       <h1>What should a payments ops team fix first?</h1>
       <p class="lead">I analysed <b>37,218</b> U.S. consumer complaints about money transfers
       and digital wallets. Here’s what the data says.</p>
       <div class="spacer"></div>
       <div class="byline"><b>Basil Ado Eyombo</b><span>Swipe →</span></div>""",

    # 2. The data
    """<div class="kicker">The data</div>
       <h2>One year of real complaints to the U.S. regulator</h2>
       <div class="tiles">
         <div class="tile"><div class="num">37,218</div><div>complaints</div></div>
         <div class="tile"><div class="num">476</div><div>companies</div></div>
         <div class="tile"><div class="num">12</div><div>months: 19 Oct 2025 – 16 Oct 2026</div></div>
         <div class="tile"><div class="num">16 → 5</div><div>issue types grouped into root causes, each with an owner team</div></div>
       </div>
       <div class="spacer"></div>
       <div class="source"><b>Source:</b> CFPB Consumer Complaint Database<br>
       consumerfinance.gov/data-research/consumer-complaints<br>
       Product: “Money transfer, virtual currency, or money service”</div>""",

    # 3. What are customers complaining about?
    f"""<div class="kicker">Question 1</div>
       <h2>What are customers complaining about?</h2>
       <div class="hero"><span class="big">48%</span><span>of complaints are about <b>fraud</b>:
       scams and unauthorised transactions.</span></div>
       <div class="panel"><div class="ptitle">Complaints by root cause</div>
       {hbar_chart([("Fraud", 17878, True), ("Transaction failure", 9487, False),
                    ("Account access", 6439, False), ("Fees &amp; disclosures", 1807, False),
                    ("Customer service", 1607, False)], 17878, lambda v: f"{v:,}")}</div>""",

    # 4. Is it getting worse?
    f"""<div class="kicker">Question 2</div>
       <h2>Is it getting worse?</h2>
       <div class="hero"><span class="big">+32%</span><span>more complaints per day,
       from Nov 2025 to Sep 2026.</span></div>
       <div class="panel"><div class="ptitle">Average complaints per day, full months only</div>
       {line_chart([("Nov", 86.8), ("Dec", 101.6), ("Jan", 112.2), ("Feb", 98.8), ("Mar", 109.5),
                    ("Apr", 115.3), ("May", 103.7), ("Jun", 101.4), ("Jul", 113.1), ("Aug", 104.9),
                    ("Sep", 114.8)])}</div>
       <p class="note">Per day, so short months like February compare fairly.</p>""",

    # 5. Answered on time?
    f"""<div class="kicker">Question 3</div>
       <h2>Are customers answered on time?</h2>
       <div class="hero"><span class="big">97.8%</span><span>are. But the late replies
       aren’t spread evenly, and fraud isn’t where people wait.</span></div>
       <div class="panel"><div class="ptitle">% of complaints answered late, by root cause</div>
       {hbar_chart([("Transaction failure", 4.4, True), ("Fees &amp; disclosures", 2.9, False),
                    ("Customer service", 2.4, False), ("Fraud", 1.3, False),
                    ("Account access", 1.1, False)], 4.4, pct1)}</div>
       <p class="note">Late = the company replied after the CFPB deadline.</p>""",

    # 6. Where do late replies come from?
    """<div class="kicker">Question 4</div>
       <h2>Where do the late replies come from?</h2>
       <div class="hero"><span class="big">1</span><span>company. <b>TClub</b> answered
       <b>86%</b> of its complaints late.</span></div>
       <div class="compare">
         <div class="cbox"><div class="num">0.8%</div><div>of all complaints</div></div>
         <div class="arrow">→</div>
         <div class="cbox hl"><div class="num">31%</div><div>of all late replies</div></div>
       </div>
       <div class="spacer"></div>
       <p class="note">246 of TClub’s 286 complaints got a late reply: almost 1 in 3 of the
       791 late replies in the whole dataset.</p>""",

    # 7. Top 10 ranking
    f"""<div class="kicker">The ranking</div>
       <h2>The 10 latest-replying companies</h2>
       <div class="panel"><div class="ptitle">% answered late · companies with 100+ complaints</div>
       {hbar_chart([("TClub Inc", 86.0, True), ("Robinhood Markets", 7.4, False),
                    ("Foris DAX, Inc.", 5.8, False), ("TransferWise (Wise)", 4.2, False),
                    ("Skrill USA", 3.6, False), ("Coinbase", 1.8, False),
                    ("Payward (Kraken)", 1.1, False), ("Block, Inc.", 0.8, False),
                    ("Bank of America", 0.5, False), ("Remitly", 0.3, False)],
                   86.0, pct1, label_w=350, bar_h=40, gap=18)}</div>
       <p class="note"><b>20 of the 31</b> largest companies were never late, including
       PayPal, Chase, Wells Fargo and Chime.</p>""",

    # 8. The check that changed the conclusion
    f"""<div class="kicker">The check that changed my conclusion</div>
       <h2>Before blaming a team, check for one big player</h2>
       <p class="lead small">Transaction failures looked slowest. But TClub’s complaints are
       mostly transaction failures, so I re-ran it without TClub.</p>
       <div class="panel"><div class="ptitle">% answered late, by root cause</div>{legend_dumbbell}
       {dumbbell_chart([("Transaction failure", 4.43, 2.47, True), ("Fees &amp; disclosures", 2.87, 2.49, False),
                        ("Customer service", 2.36, 2.11, False), ("Fraud", 1.31, 1.04, False),
                        ("Account access", 1.07, 1.05, False)])}</div>
       <p class="note">4.4% → 2.5%: level with fees, still about twice the rate for fraud.</p>""",

    # 9. So what
    """<div class="kicker">So what</div>
       <h2>What I’d fix first</h2>
       <div class="actions">
         <div class="act"><div class="n">1</div><div><b>Escalate TClub.</b><br>One partner
         causes 31% of late replies. Fix it at the source.</div></div>
         <div class="act"><div class="n">2</div><div><b>Prevent fraud, don’t just answer it.</b><br>
         48% of complaints, already answered on time. The win is fewer scams getting through.</div></div>
         <div class="act"><div class="n">3</div><div><b>Plan for more volume.</b><br>+32% complaints
         per day in a year. Staff for today’s rate, not last year’s.</div></div>
       </div>""",

    # 10. How I built it + call to action
    """<div class="kicker">How I built it</div>
       <h2>From raw CSV to dashboard</h2>
       <div class="steps">
         <div class="step"><b>SQL pipeline in DuckDB</b>: 11 steps, with checks that stop the run if the data breaks</div>
         <div class="step"><b>Root-cause mapping</b>: 16 issues → 5 causes → owner teams</div>
         <div class="step"><b>Star schema + DAX in Power BI</b>: every number checked against the SQL</div>
         <div class="step"><b>Published to SQL Server</b> as a second, production-style copy</div>
       </div>
       <div class="spacer"></div>
       <div class="cta">When late replies cluster in one partner, do you escalate first, or fix
       your own process? <b>Tell me in the comments.</b></div>
       <div class="source"><b>Code, dashboard &amp; build report:</b> github.com/Eyombo/payments-complaints<br>
       <b>Data:</b> CFPB Consumer Complaint Database · <b>Basil Ado Eyombo</b></div>""",
]
assert len(slides) == N


# ---------------------------------------------------------------------------
# Page assembly
# ---------------------------------------------------------------------------
def slide_html(i: int, body: str) -> str:
    progress = (i + 1) / N * 100
    return f"""
<section class="slide">
  <div class="pano" style="left:-{i * W}px">{PANO_SVG}</div>
  <div class="content">{body}</div>
  <footer><span>Payments Complaint Intelligence</span><span>{i + 1:02d} / {N:02d}</span></footer>
  <div class="track"><div class="fill" style="width:{progress:.0f}%"></div></div>
</section>"""


CSS = f"""
@page {{ size: {W}px {H}px; margin: 0; }}
* {{ box-sizing: border-box; margin: 0; padding: 0; }}
html, body {{ background: #0b1530; -webkit-print-color-adjust: exact; print-color-adjust: exact; }}
body {{ font-family: "Segoe UI", system-ui, sans-serif; color: {INK}; }}
.slide {{ width: {W}px; height: {H}px; position: relative; overflow: hidden; page-break-after: always; }}
/* The panorama: same gradient + shapes on every slide, shifted by the slide's index. */
.pano {{ position: absolute; top: 0; width: {PANO}px; height: {H}px; background: {PANO_GRADIENT}; }}
.pano-svg {{ position: absolute; inset: 0; }}
.content {{ position: absolute; inset: 96px 88px 160px 88px; display: flex; flex-direction: column; gap: 34px; }}
.kicker {{ color: {ORANGE}; font-size: 28px; font-weight: 700; letter-spacing: 3px; text-transform: uppercase; }}
h1 {{ font-size: 104px; line-height: 1.02; font-weight: 800; letter-spacing: -2px; margin-top: 60px; }}
h2 {{ font-size: 64px; line-height: 1.08; font-weight: 800; letter-spacing: -1px; }}
.lead {{ font-size: 40px; line-height: 1.35; color: {INK_2}; max-width: 860px; }}
.lead.small {{ font-size: 32px; }}
.lead b, .hero b, .note b {{ color: {INK}; }}
.hero {{ display: flex; align-items: center; gap: 30px; font-size: 34px; line-height: 1.3; color: {INK_2}; }}
.hero .big {{ font-size: 150px; font-weight: 800; color: {ORANGE}; letter-spacing: -4px; line-height: 1; flex: none; }}
.panel {{ background: rgba(255,255,255,0.05); border: 1px solid rgba(255,255,255,0.12);
          border-radius: 28px; padding: 30px 30px 26px; }}
.ptitle {{ font-size: 26px; color: {INK_2}; margin-bottom: 24px; }}
.note {{ font-size: 28px; line-height: 1.4; color: {INK_2}; }}
.lab {{ fill: {INK}; font-size: 27px; font-family: "Segoe UI", sans-serif; }}
.val {{ fill: {INK}; font-size: 27px; font-family: "Segoe UI", sans-serif; font-variant-numeric: tabular-nums; }}
.tick {{ fill: {INK_2}; font-size: 22px; font-family: "Segoe UI", sans-serif; }}
.legend {{ display: flex; gap: 36px; font-size: 26px; color: {INK}; margin: -8px 0 18px; }}
.legend i {{ display: inline-block; width: 22px; height: 22px; border-radius: 50%; margin-right: 10px; vertical-align: -3px; }}
.tiles {{ display: grid; grid-template-columns: 1fr 1fr; gap: 24px; margin-top: 10px; }}
.tile {{ background: rgba(255,255,255,0.06); border: 1px solid rgba(255,255,255,0.12); border-radius: 28px;
         padding: 34px; font-size: 28px; line-height: 1.35; color: {INK_2}; min-height: 250px; }}
.tile .num {{ font-size: 76px; font-weight: 800; color: {INK}; margin-bottom: 8px; letter-spacing: -1px; }}
.source {{ font-size: 25px; line-height: 1.55; color: {INK_2}; border-left: 4px solid {ORANGE}; padding-left: 22px; }}
.source b {{ color: {INK}; }}
.compare {{ display: flex; align-items: center; gap: 28px; margin-top: 30px; }}
.cbox {{ flex: 1; background: rgba(255,255,255,0.06); border: 1px solid rgba(255,255,255,0.14);
         border-radius: 28px; padding: 44px 36px; font-size: 32px; color: {INK_2}; }}
.cbox .num {{ font-size: 120px; font-weight: 800; color: {BLUE}; letter-spacing: -3px; line-height: 1.05; }}
.cbox.hl {{ border-color: {ORANGE}; background: rgba(231,102,36,0.12); }}
.cbox.hl .num {{ color: {ORANGE}; }}
.arrow {{ font-size: 80px; color: {INK_2}; }}
.actions {{ display: flex; flex-direction: column; gap: 30px; margin-top: 20px; }}
.act {{ display: flex; gap: 32px; align-items: flex-start; background: rgba(255,255,255,0.06);
        border: 1px solid rgba(255,255,255,0.12); border-radius: 28px; padding: 36px; font-size: 32px;
        line-height: 1.4; color: {INK_2}; }}
.act b {{ color: {INK}; font-size: 38px; }}
.act .n {{ flex: none; width: 76px; height: 76px; border-radius: 50%; background: {ORANGE}; color: #fff;
           font-size: 42px; font-weight: 800; display: flex; align-items: center; justify-content: center; }}
.steps {{ display: flex; flex-direction: column; gap: 18px; }}
.step {{ font-size: 30px; line-height: 1.35; color: {INK_2}; padding: 22px 28px; border-radius: 22px;
         background: rgba(255,255,255,0.06); border-left: 6px solid {BLUE}; }}
.step b {{ color: {INK}; }}
.cta {{ font-size: 36px; line-height: 1.35; padding: 34px; border-radius: 28px; border: 2px solid {ORANGE};
        background: rgba(231,102,36,0.12); }}
.spacer {{ flex: 1; }}
.byline {{ display: flex; justify-content: space-between; font-size: 34px; color: {INK_2}; }}
.byline b {{ color: {INK}; }}
footer {{ position: absolute; left: 88px; right: 88px; bottom: 64px; display: flex; justify-content: space-between;
          font-size: 22px; color: {INK_2}; letter-spacing: 1px; }}
.track {{ position: absolute; left: 88px; right: 88px; bottom: 44px; height: 5px; border-radius: 3px;
          background: rgba(255,255,255,0.15); }}
.fill {{ height: 100%; border-radius: 3px; background: linear-gradient(90deg, {BLUE}, {ORANGE}); }}
"""

html = f"""<!doctype html><html lang="en"><head><meta charset="utf-8">
<title>Payments complaints carousel</title><style>{CSS}</style></head>
<body>{''.join(slide_html(i, s) for i, s in enumerate(slides))}</body></html>"""

html_path = HERE / "carousel.html"
pdf_path = HERE / "payments_complaints_carousel.pdf"
html_path.write_text(html, encoding="utf-8")

# Print to PDF with Edge in headless mode (no browser window opens).
EDGE = r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"
subprocess.run([EDGE, "--headless", "--disable-gpu", "--no-pdf-header-footer",
                f"--print-to-pdf={pdf_path}", html_path.as_uri()], check=True)
print("Wrote", pdf_path)
