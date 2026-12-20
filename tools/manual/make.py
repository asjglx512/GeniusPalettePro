import sys
# Builds manual.html: an A4 PDF manual, one job per chapter. Pictures come from shots.py (img/).
def li(items): return "<ul>" + "".join(f"<li>{i}</li>" for i in items) + "</ul>"
def ol(items): return "<ol>" + "".join(f"<li>{i}</li>" for i in items) + "</ol>"
def fig(src, cap="", cls=""): return f'<figure class="{cls}"><div class="mat"><img src="img/{src}.jpg"></div>' + (f'<figcaption>{cap}</figcaption>' if cap else '') + '</figure>'
def note(t): return f'<div class="note">{t}</div>'
def key(items): return '<ol class="key">' + "".join(f"<li>{i}</li>" for i in items) + "</ol>"

# chapter number, name, gel number, gel colour, text colour
CH = [
 (1, "Get Started", "201", "#c3e1fa", "#111"),
 (2, "Make Your Palettes", "104", "#ffdc00", "#111"),
 (3, "Build A Rig Check", "106", "#f00032", "#fff"),
 (4, "Get It Into Eos", "128", "#ff50b4", "#111"),
 (5, "Over OSC", "126", "#be009b", "#fff"),
 (6, "Tools", "120", "#005fbe", "#fff"),
 (7, "iPad And iPhone", "135", "#ff5f00", "#111"),
]
def intro(n):
    c = CH[n-1]
    return (f'<div class="slab" style="background:{c[3]};color:{c[4]}"><div class="tag"><b>{c[2]}</b><small>Chapter {n}</small></div>'
            f'<div class="st">{c[1]}</div></div>')

P = []
TOC = []
CUR = [CH[0]]
COLS = []
def page(body, toc=None):
    if body.startswith('<div class="slab"'):
        CUR[0] = CH[int(body.split("Chapter ")[1].split("<")[0]) - 1]
    COLS.append(CUR[0])
    P.append(body)
    if toc: TOC.append((toc, len(P) + 2))

# ---------- Chapter 1 ----------
page(intro(1)
 + '<h1>Load The Eos Fixture Library</h1>'
 + '<p>Do this once. Genius Palette Pro reads fixture personalities and color calibration data from the Eos fixture library that ETC publishes. Leave the file zipped.</p>'
 + ol(["On the start screen, click <b>Load Eos Fixture Library</b>.",
       "Or open Settings (⌘,), choose <b>Eos Library</b> and click <b>Choose Library Zip</b>.",
       "The page shows the file, its version, and how many fixture personalities and color calibration records it holds."])
 + '<p>When ETC publishes a newer library, click <b>Update From a Newer Zip</b>. <b>Remove</b> clears it.</p>'
 + '<h1>What You Need</h1>'
 + li(["A Mac with macOS 14 or later, or an iPad or iPhone with iPadOS or iOS 17 or later.",
       "The Eos fixture library zip from ETC.",
       "Optional: a GDTF Share account, for fixtures that are not in the Eos library.",
       "Optional: an Eos console or Eos software on the same network, for OSC."])
 + note("A show is one file. It opens on a Mac, an iPad and an iPhone, so you can share it from one device and open it on another."),
 "Get Started")

page('<h1>Add Your Fixtures</h1>'
 + '<p>Click <b>Add Fixture to Show</b> at the bottom of the sidebar. Search by name or open a manufacturer, pick a fixture and mode, then click <b>Add to Show</b>.</p>'
 + fig("addfix", "The fixture library. Search, or open a manufacturer.")
 + li(["Fixtures from the Eos library show an <b>EOS</b> badge. Fixtures from GDTF show <b>GDTF</b>. Use the Eos library first.",
       "A small colour mark beside a fixture means Eos color calibration data is held for it. Gel colors are worked out from that data and published Lee, Rosco and Gam data, so check them on the rig.",
       "<b>Search Fixtures</b>, above the Add button, finds a fixture already in your show."])
 + '<h3>From The Console</h3>'
 + '<p>Connected to Eos over OSC? Use <b>Get From Eos</b> and tick <b>Fixtures</b> to add the patched fixtures to your show, with their channels and addresses. See Chapter 5, Over OSC.</p>')

page('<h1>From A Show File</h1>'
 + '<p>A fixture taken from an Eos ASCII show file keeps the show\'s own parameters and addressing, including fixtures your venue has made or edited.</p>'
 + ol(["Click <b>Add Fixture to Show</b> and choose <b>From the Eos Library</b>.",
       "Click <b>From Show</b> and pick the ASCII file if asked.",
       "Tick the fixtures you want, or <b>Select All</b>, and click <b>Add to Show</b>."])
 + li(["Only fixtures are read. Your palettes are not changed.",
       "The venue\'s own fixtures carry a <b>CUSTOM</b> badge, with the show file named beneath. To change that name, double-click the fixture in the sidebar and edit <b>Show File Name</b>.",
       "Eos leaves gobo, color and animation wheel slots out of an ASCII file, so those come from the Eos library\'s copy of the fixture."])
 + '<h1>From GDTF Share</h1>'
 + '<p>GDTF Share is the online library of fixture files from manufacturers and the community. Use it when a fixture is missing from the Eos library.</p>'
 + ol(["Open Settings (⌘,), choose <b>GDTF Share</b> and sign in. Tick <b>Stay Signed In</b> to skip this next time.",
       "Open a manufacturer and click <b>Download</b> beside a fixture. <b>Update</b> appears when there is a newer version.",
       "Click <b>Add Fixture to Show</b>, choose <b>From the GDTF Library</b>, then <b>Add to Show</b>. Have a GDTF file already? Choose <b>From a GDTF File</b>."]))

# ---------- Chapter 2 ----------
page(intro(2)
 + '<h1>Whole Show</h1>'
 + '<p>Select <b>Whole Show</b> at the top of the sidebar to see every palette in the show.</p>'
 + fig("whole")
 + key(["<b>Color</b> and <b>Beam</b>. Color holds colour wheels, mixes, gels and CTC. Beam holds focus, zoom, iris, frost and gobos.",
        "The groups. Each shows how many of its palettes are ticked.",
        "A palette. Its tick is in the corner. Untick any you do not need.",
        "<b>Preview</b> shows the finished numbers, as they will appear on the console.",
        "<b>Export</b> writes the palettes to an Eos ASCII file."]),
 "Make Your Palettes")

page('<h1>Work On One Fixture</h1>'
 + '<p>Click a fixture in the sidebar to see only its palettes.</p>'
 + fig("fixture")
 + key(["The fixture, with its manufacturer.",
        "A palette. Click it to see what it sets.",
        "The Show Details panel lists the fixture, its mode and its footprint, with the number of palettes ticked.",
        "<b>Export</b> here writes the palettes you have selected."])
 + li(["CTC palettes are colour temperatures in Kelvin, the same on every fixture.",
       "A red note appears if two palettes share a number."]))

page('<h1>Numbering</h1>'
 + '<p>Set where numbers start in Settings (⌘,), under <b>Palette Steps</b> and <b>Gel Numbers</b>. <b>Preview</b> shows the result.</p>'
 + fig("preview")
 + li(["Drag a palette to give it another number. <b>Reset</b> puts changed numbers back.",
       "<b>Move Duplicates Apart</b> fixes repeats. <b>Move Clear</b> avoids numbers already in your show file.",
       "<b>Flexi</b> hides the empty numbers and <b>Jump To</b> goes to a number or name. Neither changes any numbers."])
 + note("Gel palettes take the gel\'s own number. L002 is palette 2, and R02, the Rosco gel with the same number, is 2.1. You can change the endings in Gel Numbers."))

page('<h1>Beam Palettes</h1>'
 + '<p>The Beam tab builds a palette for each beam function a fixture has.</p>'
 + fig("beam", "A gobo wheel, with a picture of each gobo.")
 + li(["Gobos are named from the Eos library, with a picture where one exists.",
       "Focus, Zoom, Iris and Frost are stepped in even percentages."])
 + '<h1>Whites</h1>'
 + '<p>An LED fixture can make white in more than one way, so each gets its own palette.</p>'
 + li(["<b>White</b> turns every emitter on.",
       "<b>RGB White</b> mixes white from red, green and blue only.",
       "<b>White Chip</b>, <b>Cool White</b> or <b>Warm White</b> turns on that chip alone."]))

page('<h1>Names And Templates</h1>'
 + '<h3>Display Names</h3>'
 + '<p>Give a parameter or palette your own name, such as Cold White for a white chip. Double-click a palette on a fixture\'s page, or fill in <b>Display Name</b> in the fixture\'s properties (double-click the fixture in the sidebar). The name shows in the app only. Exports keep the real names.</p>'
 + '<h3>Templates</h3>'
 + '<p>A template keeps your setup for the next show: palette steps, which groups are switched off, gel picks, numbering, Rig Check settings and the screen layout. It does not keep fixtures.</p>'
 + ol(["In Settings (⌘,), choose <b>Templates</b> and click <b>Save As New Template</b>.",
       "<b>Update</b> saves your current setup over a template. <b>Apply</b> uses it on the show you have open.",
       "Click <b>Use For New Shows</b> beside a template to start every new show from it."]))

# ---------- Chapter 3 ----------
page(intro(3)
 + '<h1>The Process</h1>'
 + '<p>A rig check is a cue list for each fixture type that steps through its colour, beam and focus so you can test every fixture before the show. Choose <b>Rig Check</b> in the sidebar.</p>'
 + fig("rig")
 + key(["Pick a fixture type. The number is its cue count. Green means its channels are set, orange means they are missing.",
        "Choose what to test: Presets, Intensity, Focus, Color or Beam Palettes.",
        "<b>Auto Rig Check</b> builds the whole list for you.",
        "The cue grid. Each tile is one cue, numbered in order.",
        "<b>Export Rig Check</b> writes the cue lists for the console."]),
 "Build A Rig Check")

page('<h1>Build It By Hand</h1>'
 + ol(["<b>Enter the channels.</b> The app asks when you add a fixture, for example <b>1-50, 61</b>. <b>T</b> means thru, as on Eos: <b>1t10</b> becomes 1-10. To change them, double-click the numbers at the top of Rig Check, or use Patch Overview. A type without channels is left out of the export.",
       "<b>Drag a palette</b> or preset into the cue grid. Drop it on a tile\'s edge to insert it between two tiles, or in the middle to join it to that cue.",
       "<b>Tidy the list.</b> Drag cues to reorder. Click, Shift-click or Command-click to select several, then right-click for <b>Copy Cue</b>, <b>Paste Cues Here</b> or <b>Remove Cue</b>.",
       "<b>Set the timing.</b> Double-click a cue for its time, hang and a note, then press <b>Return</b>. Select several and double-click one to change them all. A cue that runs on by itself shows <b>H</b> for hang or <b>F</b> for follow, with the seconds."])
 + '<h1>Picking Several At Once</h1>'
 + li(["<b>Command-click</b> picks or unpicks one tile. A picked tile gets a white and black ring.",
       "<b>Shift-click</b> picks every tile from the last one you clicked to this one.",
       "<b>Drag</b> any picked tile into the grid and all of them arrive together, in order.",
       "Click a picked tile again to put it down, or click an empty part of the page to put them all down."])
 + '<p>Preset ranges stay within one group, so a range never runs from Focus into Intensity.</p>'
 + '<h1>Lamp Commands</h1>'
 + '<p>For a fixture with commands in the Eos library, such as a reset or a fan mode, drag <b>Command</b> into the grid and choose one. It becomes two cues: the command, held as long as the fixture needs, then a release that sends the control channel back to home. Try a command on one fixture before you rely on it.</p>')

page('<h1>Auto Rig Check</h1>'
 + '<p>Click <b>Auto Rig Check</b> to build the whole list for one fixture. Choose a size, then step through the tabs and tick the cues you want.</p>'
 + fig("auto1")
 + key(["The steps: Position, Colour and Beam, then Review. Intensity appears too when the fixture has intensity cues to test.",
        "<b>Size</b>: Quick, Standard or Full.",
        "Tick the cues you want. <b>Tick Group</b> and <b>Tick All</b> do many at once.",
        "<b>Next</b> moves on. The total of cues ticked is beside it."])
 + li(["<b>Time</b> and <b>Hang</b> set the timing for the cues on that page."]))

page('<h1>Review And Build</h1>'
 + fig("auto2")
 + key(["Enter the channel numbers. A green tick says they are understood.",
        "A summary of the cues on each page, with their timing. Colour wheels that can spin say so.",
        "Set <b>Next Cue</b> to <b>Hang</b> or <b>Manual GO</b>, and choose how the lists are linked.",
        "<b>Build Rig Check</b>. Choose <b>Replace</b> to overwrite the existing cues or <b>Add to End</b> to keep them."])
 + '<p>Every cue can be refined afterwards.</p>')

page('<h1>Cue List Window</h1>'
 + '<p>Click <b>Cue List Window</b> to see the rig check as an Eos-style cue list.</p>'
 + fig("cuelist")
 + key(["Set the time for <b>All Cues</b>, and the hang, or choose <b>Manual GO</b>.",
        "<b>Written As</b> writes the list with <b>Hang</b> or <b>Follow</b>. The timing is the same, and a follow\'s number includes the fade.",
        "Edit any cue: time, hang and label.",
        "<b>Clear List</b> empties the list."])
 + li(["Set <b>Cue List</b> and <b>First Cue</b>, and choose <b>One Cue List for the Show</b> or <b>Link Each List to the Next</b>."]))

# ---------- Chapter 4 ----------
page(intro(4)
 + '<h1>Export</h1>'
 + '<p>Everything the app makes can be written as an Eos ASCII file. Load it on the console with the ASCII import.</p>'
 + li(["<b>Export Whole Show</b> or <b>Export Color Palettes</b> writes the palettes, at the bottom right of Whole Show.",
       "<b>Export Rig Check</b> writes the cue lists.",
       "<b>Export Macros</b> writes every macro on the page.",
       "Every Reference page, such as Focus Palettes, exports on its own."])
 + note("Build the show once, check it in Preview, then export the show and the rig check together.")
 + '<h1>Reference Pages</h1>'
 + '<p>Presets, Focus Palettes, Intensity Palettes, Color Palettes and Beam Palettes sit in the sidebar below Rig Check. These are the pages you build a rig check from. Bring them in from the Archive, from a show file, or from Eos over OSC.</p>',
 "Get It Into Eos")

page('<h1>The Archive</h1>'
 + '<p>The Archive keeps macros and reference palettes so you can reuse them in every show.</p>'
 + fig("archive")
 + li(["Click <b>Import</b>, or drop a file on the drop zone. A show file can also bring in fixtures: tick the ones you want.",
       "Tick the items you want, then click <b>Copy to Show</b>."]))

# ---------- Chapter 5 ----------
page(intro(5)
 + '<h1>Connect To Eos</h1>'
 + '<p>Genius Palette Pro can talk to Eos over OSC, to read the show that is open and to send your work to it. You do not need this to use the app: everything can still go in an export file.</p>'
 + fig("ipad-console", "Console (OSC) in Settings.", "w80")
 + ol(["Put your device on the same network as the console, and make sure OSC is on in Eos. For Eos on the same Mac, use <b>127.0.0.1</b>.",
       "Open Settings and choose <b>Console (OSC)</b>. Enter the <b>Console IP Address</b>. <b>TCP Port</b> starts at 3037.",
       "<b>User Number</b> is the Eos user the app works as when it sends. It starts at 98. Use a number nobody else is working as.",
       "Click <b>Connect</b>. A green dot appears, with the show\'s name and what is in it. <b>Refresh</b> reads it again."]),
 "Over OSC")

page('<h1>Get From Eos</h1>'
 + '<p>Once connected, click <b>Choose What To Get</b>. Tick what you want and click <b>Add</b>. Nothing changes on Eos.</p>'
 + li(["<b>Fixtures</b> adds the patched fixtures to your show, with their channels and addresses. Check each one is the right fixture and mode.",
       "<b>Reference</b> adds focus palettes, intensity palettes and presets to the Reference pages, ready for Rig Check cues. Open a list to take just some of them.",
       "<b>Numbers In Use</b> notes which palette, macro and cue list numbers are taken. A number of yours turns red when it would land on one. <b>Remove</b> forgets them."])
 + note("<b>Try it on a spare show first.</b> Get From Eos only reads, but Send To Eos changes the show that is open on the console.")
 + '<h1>Send To Eos</h1>'
 + '<p>Before anything is sent, the app shows what will go, which numbers are free and which are already taken on Eos. It asks before it replaces anything. Palettes and cues are recorded in Blind.</p>'
 + '<h3>Palettes And Gels</h3>'
 + li(["Right-click a palette or gel (touch and hold on iPad), choose <b>Send To Eos</b>, change the number if you want, and click <b>Send</b>. If the number is taken, the button says <b>Replace On Eos</b>.",
       "For several at once, choose <b>Send All To Eos</b>, or click <b>Send To Eos</b> at the bottom of the window. For numbers already on Eos, choose <b>Skip</b> or <b>Replace On Eos</b>.",
       "Palettes are recorded By Type, so the channel beside each fixture type must be patched on Eos first. The app tells you if it is not."]))

page('<h1>Send The Rest</h1>'
 + '<h3>Presets, Focus And Intensity Palettes</h3>'
 + '<p>Right-click one on its Reference page and choose <b>Send To Eos</b>. If it is already on Eos, <b>Rename On Eos</b> gives it your name.</p>'
 + '<h3>Macros</h3>'
 + '<p>Right-click a macro and choose <b>Send To Eos</b>. The app types it into the Macro Editor for you and checks how it reads afterwards.</p>'
 + '<h3>Patch</h3>'
 + '<p>In <b>Patch Overview</b>, click <b>Send To Eos</b>. The app lists the channels it will patch, with any it cannot and why. Channels already patched on Eos are left alone. On iPhone the button is on the Patch page.</p>'
 + '<h3>Rig Check</h3>'
 + li(["In Rig Check, click <b>Send To Eos</b>. You see each cue list, how many cues it has, and whether its number is free.",
       "If the cues need channels or palettes that are not on Eos yet, the app lists them and sends those first.",
       "<b>Values That Won\'t Be Sent</b> lists anything that cannot go over OSC. <b>Stop</b> ends a send part of the way through."])
 + note("<b>Not everything can go over OSC yet</b>, including some beam palettes and some macro commands. The app says which. Use Export for those."))

# ---------- Chapter 6 ----------
page(intro(6)
 + '<h1>Macros</h1>'
 + '<p>Choose <b>Macros</b> in the sidebar. Every macro sits on a numbered grid, 200 slots to a page, in blocks of five like the console.</p>'
 + fig("macros")
 + li(["Double-click an empty slot to make a new macro. Edit its label, mode and contents at the bottom.",
       "<b>Flexi</b> hides the empty numbers and <b>Jump To</b> goes to a number or name. The arrows move between pages.",
       "Click a macro and press <b>Delete</b>. A box asks first. Undo brings it back.",
       "Import macros from an Eos ASCII file or with <b>Add From Archive</b>."]),
 "Tools")

page('<h1>Patch Overview</h1>'
 + '<p>Choose <b>Patch Overview</b> to see every fixture type, channel and DMX address in one place.</p>'
 + fig("patch")
 + key(["Type the universe and address into a row, then press <b>Return</b>. Type <b>/</b> after the universe to move to the address: <b>1</b>, <b>/</b>, <b>211</b>.",
        "Channels. <b>T</b> means thru: <b>11t20</b> becomes 11-20. Or drag across the channels to patch them.",
        "The <b>DMX Addresses</b> grid shows one universe at a time. Each fixture\'s first address has a bold outline. Overlaps are flagged.",
        "<b>Send To Eos</b> patches the channels on the console.",
        "<b>Export Whole Show</b> writes the show."]))

page('<h1>Undo And Backups</h1>'
 + li(["<b>Undo</b> (⌘Z) takes back ticks, palette moves and names, channels, patching and Rig Check clears.",
       "A show is backed up when you open it and every fifteen minutes while it changes. The last ten are kept.",
       "To go back to one, choose <b>Revert To Backup</b> in the File menu, or the show menu on iPad and iPhone. The show as it is now is backed up first.",
       "<b>Duplicate Show</b> saves a copy under a new name."])
 + '<h1>Search Everything</h1>'
 + '<p>Press <b>⌘K</b> to search the app and go straight to what you find. <b>⌘F</b> searches the fixtures in your show.</p>'
 + fig("search", "", "w80"))

page('<h1>Workflow Mode</h1>'
 + '<p>Workflow mode turns the sidebar into four steps: Add Fixtures, Review Palettes, Rig Check and Export. Press <b>⇧⌘M</b>, or choose <b>Workflow</b> in Settings.</p>'
 + '<h1>Personality Wizard</h1>'
 + '<p>If a fixture has a parameter on the wrong channel, or is missing one, open its properties and use the <b>Personality Wizard</b>.</p>'
 + ol(["Double-click the fixture in the sidebar to open its properties.",
       "Set which Eos parameter is on which DMX channel, its home value and its slots.",
       "Click <b>Use This Personality</b>."])
 + '<p>The change is kept with the show. <b>Reset to Library / GDTF</b> undoes it.</p>')

# ---------- Chapter 7 ----------
page(intro(7)
 + '<h1>iPad</h1>'
 + '<p>The iPad has the same pages as the Mac, with the sidebar on the left. It works in landscape, portrait and Split View, and needs iPadOS 17 or later.</p>'
 + fig("ipad-rig", "Rig Check on iPad. Auto Rig Check and Send To Eos are in the title bar.")
 + li(["Tap <b>Select</b> to pick several palettes or cues, then <b>Add</b> for one at a time or <b>Range</b> for everything between two taps. Tap <b>Done</b> to finish.",
       "Touch and hold a palette or fixture for its menu. Swipe a fixture in the sidebar to remove it.",
       "The show menu has Undo, Duplicate, backups and <b>Share Show</b>."]),
 "iPad And iPhone")

page('<h1>iPhone</h1>'
 + '<p>The tabs along the bottom are <b>Show</b>, <b>Palettes</b>, <b>Rig Check</b>, <b>Patch</b> and <b>More</b>. It needs iOS 17 or later.</p>'
 + '<div class="phones"><img src="img/phone-palettes.jpg"><img src="img/phone-rig.jpg"><img src="img/phone-cues.jpg"></div>'
 + li(["More holds Macros, Archive and Settings.",
       "Rig Check has Auto Rig Check and the Cue List. Palettes has Preview, in the top right.",
       "Tap the show\'s name for Undo, Redo, Search, Duplicate, Revert To Backup and Share Show.",
       "<b>Archive</b> imports Eos ASCII files and Genius Palette Pro files from Files.",
       "Settings has <b>Console (OSC)</b>. <b>Send To Eos</b> sits at the bottom of the Palettes, Rig Check and Patch pages."]))

P[-1] += ('<h1>Keeping In Touch</h1><p>Website: www.geniuspalette.app<br>Support: support@geniuspalette.app</p>'
 + '<p class="legal">Genius Palette Pro is an independent product. It is not affiliated with, endorsed by or sponsored by Electronic Theatre Controls, Inc. Eos is a trademark of Electronic Theatre Controls, Inc. GDTF is developed by MA Lighting, Robe and Vectorworks, who are not affiliated with this product. All other trademarks belong to their owners.</p>')

# ---------- cover and contents ----------
names = ["L201","L104","L106","L128","L126","L120","L135"]
fan = "".join(f'<span style="background:{c[3]};color:{c[4]};transform:rotate({(i-3)*12}deg)"><b>{c[2]}</b><small>Gel</small></span>' for i, c in enumerate(CH))
cover = ('<div class="cover"><img class="big" src="icon.png"><div class="h0">Genius Palette Pro<br>Instruction Manual</div>'
         '<p class="what">Colour and Beam palettes, rig checks and Eos export, for Mac, iPad and iPhone.</p>'
         '<p class="fine">www.geniuspalette.app</p></div>'
         '<div class="rule big">' + "".join(f'<i style="background:{c[3]}"></i>' for c in CH) + '</div>')
rows = "".join(f'<tr><td class="cn" style="background:{CH[i][3]};color:{CH[i][4]}">{CH[i][2]}</td><td class="ct">{t}</td><td class="cp">{p}</td></tr>' for i, (t, p) in enumerate(TOC))
contents = ('<h1>Contents</h1><table class="toc">' + rows + '</table>'
  '<h3>How To Read This Manual</h3><p>Each chapter is a job, in the order you do it. Numbered marks on a picture match the numbered notes beneath it. Button names are in bold and match the app exactly.</p>')
P.insert(0, contents); COLS.insert(0, CH[0])
P.insert(0, cover); COLS.insert(0, CH[0])

N = len(P)
css = """
@page{size:A4;margin:0}
*{box-sizing:border-box}
:root{--ink:#161412;--card:#fffdf8;--mono:ui-monospace,"SF Mono",Menlo,monospace;--cond:"Avenir Next Condensed","Helvetica Neue","Arial Narrow",sans-serif}
body{margin:0;font:17.5px/1.5 "Helvetica Neue",Arial,sans-serif;color:var(--ink)}
.page{width:210mm;height:297mm;padding:0 19mm;position:relative;overflow:hidden;page-break-after:always;background:var(--card)}
.page:last-child{page-break-after:auto}
.hd{display:flex;align-items:center;gap:9px;padding:9mm 0 5mm;font-size:13px}
.hd img{width:24px;height:24px}.hd b{margin-right:auto;font-size:14px}
.hd i,.cn1 i{font:600 10px var(--mono);font-style:normal;letter-spacing:.12em;border:1.5px solid var(--ink);border-radius:20px;padding:2px 8px}
.rule{position:absolute;left:19mm;right:19mm;bottom:14mm;display:flex;height:6px}.rule i{flex:1}
.ft{position:absolute;left:19mm;right:19mm;bottom:8mm;display:flex;justify-content:space-between;font:10.5px var(--mono);opacity:.6}
.slab{margin:0 -19mm 4mm;padding:11mm 19mm 10mm;display:flex;align-items:flex-end;justify-content:space-between;gap:10mm}
.tag b{display:block;font:700 92px/.82 var(--cond)}
.tag small{display:block;margin-top:10px;font:600 11px var(--mono);text-transform:uppercase;letter-spacing:.1em}
.st{font:700 46px/1 var(--cond);text-align:right}
h1{font:700 34px/1.02 var(--cond);margin:20px 0 8px}
h3{font-size:19px;margin:15px 0 4px}
p{margin:7px 0}ul,ol{margin:7px 0;padding-left:22px}li{margin:5px 0}
ul li::marker{color:var(--ink)}
ol.key{list-style:none;padding:0;counter-reset:k;margin:10px 0}
ol.key li{counter-increment:k;position:relative;padding-left:38px;margin:8px 0}
ol.key li::before{content:counter(k);position:absolute;left:0;top:0;width:27px;height:27px;border-radius:50%;background:var(--ink);color:#fff;border:2px solid #fff;box-shadow:0 0 0 1px var(--ink);font:700 14px var(--cond);display:flex;align-items:center;justify-content:center}
figure{margin:12px 0}
.mat{background:var(--c);border-radius:4mm;padding:6mm}
figure img{width:100%;display:block;border:5px solid var(--card);border-radius:11px;box-shadow:0 10px 24px rgba(0,0,0,.22)}
figure.w80{width:80%}
figcaption{font:11.5px var(--mono);margin-top:6px}
.note{border-top:7px solid var(--c);padding-top:9px;margin:16px 0}
.legal{font:10.5px/1.5 var(--mono);opacity:.65}
.phones{display:flex;justify-content:center;gap:12px;margin:12px 0;background:var(--c);border-radius:4mm;padding:6mm}.phones img{width:27%;border:5px solid var(--card);border-radius:14px;box-shadow:0 10px 24px rgba(0,0,0,.22)}
.cover{padding-top:62mm}.cover .big{width:46mm;height:46mm;border-radius:10mm;display:block}.rule.big{bottom:0;left:0;right:0;height:22mm}
.cn1{display:flex;align-items:center;gap:10px}.cn1 img{width:38px;height:38px}.cn1 b{margin-right:auto;font-size:18px}
.fan{position:relative;height:98mm;margin:6mm 0 2mm}
.fan span{position:absolute;left:50%;bottom:10mm;width:30mm;height:88mm;margin-left:-15mm;border-radius:3mm 3mm 15mm 15mm;transform-origin:50% calc(100% - 11mm);padding:4mm 3mm;box-shadow:0 0 0 1px rgba(0,0,0,.12),-6px 4px 14px rgba(0,0,0,.16)}
.fan span b{display:block;font:700 30px/1 var(--cond)}.fan span small{display:block;margin-top:3px;font:600 9px var(--mono);text-transform:uppercase;letter-spacing:.06em}
.fan u{position:absolute;left:50%;bottom:14mm;width:9mm;height:9mm;margin-left:-4.5mm;border-radius:50%;background:radial-gradient(circle at 35% 30%,#fff3bf,#c9a22f 55%,#7d6112);box-shadow:0 2px 5px rgba(0,0,0,.45)}
.h0{font:700 84px/.96 var(--cond);margin-top:16mm}
.what{margin-top:7mm;max-width:28em}.fine{font:12px var(--mono);opacity:.6}
table.toc{width:100%;border-collapse:collapse;margin:14px 0 20px;font-size:21px}
.toc td{padding:10px 0;border-bottom:1.5px solid var(--ink)}
.toc .cn{font:700 28px var(--cond);width:22mm;text-align:center;border-bottom:1.5px solid var(--ink)}.toc .ct{padding-left:14px;font-weight:600}.toc .cp{text-align:right;font:14px var(--mono)}
"""
rule = '<div class="rule">' + "".join(f'<i style="background:{c[3]}"></i>' for c in CH) + '</div>'
out = ["<!doctype html><meta charset=utf-8><title>Genius Palette Pro Instruction Manual</title><style>" + css + "</style>"]
for i, body in enumerate(P, 1):
    c = COLS[i-1]
    hd = '' if i == 1 or body.startswith('<div class="slab"') else '<div class="hd"><img src="icon.png"><b>Genius Palette Pro</b><i>MANUAL</i></div>'
    foot = '' if i == 1 else f'{rule}<div class="ft"><span>Genius Palette Pro · Instruction Manual</span><span>Page {i} of {N}</span></div>'
    out.append(f'<div class="page" style="--c:{c[3]}">{hd}{body}{foot}</div>')
open("manual.html", "w").write("".join(out))
print(N)
