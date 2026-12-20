import html, sys
def li(items): return "<ul>" + "".join(f"<li>{i}</li>" for i in items) + "</ul>"
def ol(items): return "<ol>" + "".join(f"<li>{i}</li>" for i in items) + "</ol>"
sections = []
def h(t):
    sections.append(t)
    return f'<h2><span class="n">{len(sections)}</span>{t}</h2>'
def fig(src, cap, cls=""): return f'<figure class="{cls}"><img src="{src}"><figcaption>{cap}</figcaption></figure>'
def note(t): return f'<div class="note">{t}</div>'

P = []  # pages

P.append(
'<p>Genius Palette Pro builds Colour and Beam palettes for every fixture in your show, numbers them for you, and gets them into Eos, as a file or over OSC. It uses the Eos fixture library, with GDTF as a backup.</p>'
+ h("Load The Eos Fixture Library")
+ '<p>Do this once. Genius Palette Pro reads fixture personalities and color calibration data from the Eos fixture library zip that ETC publishes. Leave the file zipped.</p>'
+ li(["On the start screen, or on a blank window, click <b>Load Eos Fixture Library</b>.",
      "Or open Settings (⌘,), choose <b>Eos Library</b> and click <b>Choose Library Zip</b>.",
      "The page then shows the file, version, number of fixture personalities and color calibration records.",
      "When ETC publishes a newer library, click <b>Update From a Newer Zip</b>. <b>Remove</b> clears it."])
+ h("Add Your Fixtures")
+ '<div class="side"><div><p>Click <b>Add Fixture to Show</b> at the bottom of the sidebar to pick from the library. Fixtures from the Eos library show an <b>EOS</b> badge. Fixtures from GDTF show a <b>GDTF</b> badge.</p>'
+ li(["Use the Eos library first. Use GDTF when a fixture is missing.",
      "Fixtures your venue has made or edited can be taken from a show file (see Fixtures From A Show File).",
      "Sign in to GDTF Share to download fixtures straight into the app.",
      "Use <b>Search Fixtures</b> to find a fixture already in the show.",
      "A small mark beside a fixture's name, in the sidebar and in Patch Overview, means there is Eos color calibration data for it. Gel colors are worked out from that data and published Lee, Rosco and Gam data, so check them on the rig."])
+ '</div><img src="start.jpg" style="width:150px"></div>')

P.append(
 h("Add Fixtures From GDTF Share")
+ '<p>GDTF Share is the online library of GDTF fixture files from manufacturers and the lighting community. Use it when a fixture is not in the Eos library. You need a GDTF Share account. The sign-in card has a Create an Account link.</p>'
+ '<h3>Download Fixtures</h3>'
+ li(["Open Settings (⌘,) and choose <b>GDTF Share</b>. Enter your User Name and Password and click <b>Sign In</b>. Tick <b>Stay Signed In</b> to skip this next time.",
      "Type in <b>Search Manufacturers</b> to narrow the list. <b>Manufacturer Files Only</b> hides community uploads.",
      "Open a manufacturer to see its fixtures, with their modes and channel counts. Click <b>Download</b> beside a fixture. A tick means you already have the latest version, and <b>Update</b> appears when there is a newer one.",
      "To fetch a whole range at once, tick the manufacturers and click <b>Download Chosen</b>. The counter shows how many are chosen."])
+ fig("gdtf.jpg", "GDTF Share in Settings, listing fixtures from each manufacturer.", "w70")
+ '<h3>Add Them To The Show</h3>'
+ '<div class="side"><div>' + li(["Click <b>Add Fixture to Show</b> in the sidebar and choose <b>From the GDTF Library</b>.",
      "Search your downloads and click <b>Add to Show</b>. Fixtures already in the show say <b>Added</b>.",
      "Have a GDTF file already? Choose <b>From a GDTF File</b> instead."]) + '</div><img src="add.jpg" style="width:230px"></div>')

P.append(
 h("Whole Show")
+ '<p>Select <b>Whole Show</b> in the sidebar. Three tabs sit at the top:</p>'
+ li(["<b>Color</b> lists every colour palette for the show, built from each fixture's colour wheels, mixes, gels and CTC. CTC palettes are colour temperatures in Kelvin, the same on every fixture.",
      "<b>Beam</b> lists focus, zoom, iris, frost and gobo palettes, with gobo pictures.",
      "<b>Preview</b> shows the finished palette numbers, laid out as they will appear on the console."])
+ fig("whole.jpg", "Whole Show: the Color and Beam tabs, with Preview beside them.", "w48")
+ h("Work On One Fixture")
+ '<p>Click a fixture in the sidebar to see only its palettes. The header shows the fixture and its manufacturer.</p>'
+ li(["Use the Color and Beam tabs, then the groups beneath them, such as Color Wheel, Color Mixes, CTC and Gel Colors. Each group shows how many palettes are ticked.",
      "Click a palette to see what it sets, in the panel on the right. This does not tick or untick it.",
      "Untick any palette you do not need, with the tick in its corner. The total at the top right updates, and a red note appears if two palettes share a number.",
      "Click <b>Export Fixture</b> to export just this fixture."])
+ h("Numbering")
+ '<p>Set where numbers start in Settings (⌘,), under <b>Palette Steps</b> and <b>Gel Numbers</b>.</p>'
+ li(["Drag a palette to give it another number. <b>Reset</b> puts changed numbers back.",
      "Clashes are flagged: <b>Move Duplicates Apart</b> fixes repeats, <b>Move Clear</b> those in your show file.",
      "<b>Flexi</b> hides the empty numbers and <b>Jump To</b> goes to a number or name. Neither changes any numbers."])
+ fig("prev.jpg", "The Preview tab, with Flexi and Jump To beside the numbered grid.", "w48")
+ h("Export")
+ '<p>Click <b>Export Whole Show</b> at the bottom right to write the palettes as an Eos ASCII file, ready to load on the console. To send them without a file, see Send To Eos.</p>')

P.append(
 h("Fixtures From A Show File")
+ '<p>A fixture taken from an Eos ASCII show file keeps the show\'s own parameters and addressing, including fixtures your venue has made or edited.</p>'
+ ol(["Click <b>Add Fixture to Show</b>, choose <b>From the Eos Library</b>, then click <b>From Show</b>. Pick the ASCII file if asked.",
      "Tick the fixtures you want, or <b>Select All</b>, and click <b>Add to Show</b>."])
+ li(["Only fixtures are read from the file. Your palettes are not changed.",
      "The venue\'s own fixtures carry a <b>CUSTOM</b> badge.",
      "The line under each of these fixtures shows the show file it came from. To change it, double-click the fixture in the sidebar and edit <b>Show File Name</b>.",
      "Eos leaves gobo, color and animation wheel slots out of an ASCII file, so these come from the Eos library\'s copy of the fixture. Gobos you have swapped in the venue show the library\'s names and pictures."])
+ h("Whites And Color Mixes")
+ '<p>An LED fixture can make white in more than one way, so each gets its own palette.</p>'
+ li(["<b>White</b> turns every emitter on.",
      "<b>RGB White</b> mixes white from red, green and blue only, where the fixture has other emitters as well.",
      "<b>White Chip</b>, <b>Cool White</b> or <b>Warm White</b> turns on that chip alone."])
+ h("Display Names")
+ '<p>Give a parameter or a palette your own name, such as Cold White for a white chip. Double-click a palette on a fixture\'s page, or fill in <b>Display Name</b> in the fixture\'s properties (double-click it in the sidebar). The new name is shown in the app only. Exports keep the real names.</p>'
+ h("Templates")
+ '<p>A template keeps your setup for the next show: palette steps, which palette groups are switched off, gel picks, numbering, Rig Check settings and the screen layout. It does not keep fixtures.</p>'
+ li(["In Settings (⌘,), choose <b>Templates</b> and click <b>Save As New Template</b>.",
      "<b>Update</b> saves your current setup over a template. <b>Apply</b> uses a template on the show you have open.",
      "To start every new show from one, click <b>Use For New Shows</b> beside it, or choose it in the template menu on the start screen."])
)

P.append(
 h("Rig Check: The Process")
+ '<p>A rig check is a cue list for each fixture type that steps through its colour, beam and focus so you can test every fixture before the show. You build one cue list per fixture type. Select <b>Rig Check</b> under Tools to start.</p>'
+ ol(["<b>Pick a fixture type.</b> Choose it from the drop-down at the top of Rig Check, or click it in the sidebar. The drop-down shows how many cues each type has, with a green dot when its channels are set and an orange one when they are missing.",
      "<b>Enter its channels.</b> The app asks for them when you add a fixture, for example <b>1-50, 61</b>. <b>T</b> means thru, as on the Eos software: <b>1t10</b> becomes 1-10. To change them, double-click the numbers at the top of Rig Check, or use Patch Overview. A type without channels is left out of the export.",
      "<b>Choose what to test.</b> Use the tabs at the top: Presets, Intensity Palettes, Focus Palettes, Color Palettes and Beam Palettes. Open a group such as Color Wheel to see its palettes.",
      "<b>Build the cues.</b> Drag a palette or preset into the cue grid below. Each tile in the grid is one cue, numbered in order. Drop it on a tile's edge to insert it between two tiles, or in the middle to join it to that cue.",
      "<b>Tidy the list.</b> Drag cues to reorder them. Click, Shift-click or Command-click to select several, then right-click to <b>Copy Cue</b>, <b>Paste Cues Here</b> or <b>Remove Cue</b>.",
      "<b>Set the timing.</b> Double-click a cue to set its time, hang and a note, then press <b>Return</b>. To change several at once, select them and double-click one. A cue that runs on by itself shows <b>H</b> for hang or <b>F</b> for follow, with the seconds.",
      "<b>Export.</b> Click <b>Export Rig Check</b> at the bottom right to write the cue lists for the console."])
+ '<p>Short of time? Click <b>Auto Rig Check</b> to build the whole list for you, then refine it.</p>'
+ fig("rig.jpg", "Rig Check for one fixture type. Palettes above, the cue grid below.")
)

P.append(
 h("Picking Several At Once")
+ '<p>You do not need to drag palettes and presets one at a time. In the palette tabs and on the preset cards:</p>'
+ li(["<b>Command-click</b> picks or unpicks one tile. A picked tile gets a white and black ring.",
      "<b>Shift-click</b> (or Shift and Command together) picks every tile from the last one you clicked to this one.",
      "<b>Drag</b> any picked tile into the cue grid and all of them arrive together, in order.",
      "<b>Click a picked tile again</b> to put it down, or click an empty part of the page to put them all down."])
+ '<p>Preset ranges stay within one group, so a range never runs across, say, Focus into Intensity.</p>'
+ h("Lamp Commands")
+ '<p>For a fixture with commands in the Eos library, such as a reset or a fan mode, drag <b>Command</b> into the cue grid and choose one. It becomes two cues: the command, held as long as the fixture needs, then a release that sends the control channel back to home. Try a command on one fixture before you rely on it.</p>'
+ h("Auto Rig Check")
+ '<div class="side"><div><p>Click <b>Auto Rig Check</b> to build the whole list for one fixture.</p>'
+ li(["Pick a size: <b>Quick</b>, <b>Standard</b> or <b>Full</b>.",
      "Step through Intensity, Position, Colour and Beam and tick the cues you want.",
      "On Review, enter the channel numbers, set <b>Next Cue</b> to <b>Hang</b> or <b>Manual GO</b>, and choose how the cue lists are linked.",
      "Click <b>Build Rig Check</b>. Cues already in the list are replaced."])
+ '<p>Every cue can be refined afterwards in the Cue List.</p></div><img src="auto.jpg" style="width:290px"></div>'
+ h("Cue List Window")
+ '<div class="side"><div><p>Click <b>Cue List Window</b> to see the rig check as an Eos-style cue list.</p>'
+ li(["Set <b>Cue List</b> and <b>First Cue</b> numbers, and choose <b>One Cue List for the Show</b> or <b>Link Each List to the Next</b>.",
      "Set the time and hang for <b>All Cues</b>, choose <b>Manual GO</b>, or edit any single cue.",
      "<b>Written As</b> writes the list with <b>Hang</b> or <b>Follow</b>. The timing is the same, and a follow's number includes the fade.",
      "Edit labels in the Label column. <b>Clear List</b> empties the list."])
+ '</div><img src="cuelist.jpg" style="width:300px"></div>'
+ h("Reference Pages")
+ '<p>Under Reference in the sidebar: Presets, Focus Palettes, Intensity Palettes, Color Palettes and Beam Palettes. These are the pages you build a rig check from. Export any page on its own.</p>')

P.append(
 h("Beam Palettes")
+ '<p>The Beam tab builds a palette for each beam function a fixture has. Each shows its pictures, names and numbers.</p>'
+ li(["Gobos are named from the Eos library, with a picture where one exists.",
      "Focus, Zoom, Iris and Frost are stepped in even percentages."])
+ fig("beam.jpg", "Beam palettes for one fixture, here a gobo wheel with a picture of each gobo.", "w55")
+ h("Macros")
+ '<p>Select <b>Macros</b> under Tools. Every macro sits on a numbered grid, 200 slots to a page, in blocks of five like the console.</p>'
+ li(["Click an empty slot to select it, and <b>double-click</b> it to make a new macro. Edit the label, mode and contents at the bottom.",
      "<b>Flexi</b> hides the empty numbers and <b>Jump To</b> goes to a macro number or name. Neither changes any numbers. The arrows beside them move between pages.",
      "Click a macro and press <b>Delete</b> or <b>Backspace</b>. A box asks first, and <b>Return</b> confirms. Undo brings it back.",
      "Import macros from an Eos ASCII file or with <b>Add From Archive</b>, then export the lot. Every macro on the page is exported."])
+ fig("macros.jpg", "The macro grid, with Flexi, Jump To and the page arrows on the right.", "w75")
)

P.append(
 h("Patch Overview")
+ '<p>Select <b>Patch Overview</b> under Tools to see every fixture type, channel and DMX address in one place.</p>'
+ li(["The type list shows each type's channels, units, DMX footprint, universe and address, where it ends and the next free address. Types with Eos color calibration data carry the calibration mark.",
      "Type the universe and address into a row, then press <b>Return</b> or click away. Typing a universe for a type that is not patched puts it at the first free address. Type <b>/</b> after the universe to move to the address: <b>1</b>, <b>/</b>, <b>211</b>.",
      "Or drag across the channels to patch them. The first free address is filled in for you.",
      "In channel boxes, <b>T</b> means thru: <b>11t20</b> becomes 11-20.",
      "The <b>DMX Addresses</b> grid shows one universe at a time. Use the arrows or type a universe number between them. Each fixture's first address has a bold outline, and any overlap is flagged.",
      "Click a fixture in the sidebar and its channels and addresses are highlighted."])
+ fig("patch.jpg", "Patch Overview: types and channels above, the universe grid below.")
+ h("Archive")
+ '<p>The Archive keeps macros and reference palettes so you can reuse them in every show.</p>'
+ li(["Click <b>Import</b>, or drop a file on the drop zone. A show file can also bring in fixtures: tick the ones you want.",
      "Tick the items you want and click <b>Copy to Show</b>."])
+ note("<b>Tip.</b> Build the show once, check it in Preview, then export the show and the rig check together. Load the file on the console with the Eos ASCII import.")
)
P.append(
 h("Connect To Eos")
+ '<p>Genius Palette Pro can talk to Eos over OSC, to read the show that is open and to send your work to it. You do not need this to use the app: everything can still go in an export file.</p>'
+ ol(["Put your Mac, iPad or iPhone on the same network as the console, and make sure OSC is switched on in Eos. For Eos running on the same Mac, the address is <b>127.0.0.1</b>.",
      "Open Settings and choose <b>Console (OSC)</b>.",
      "Enter the <b>Console IP Address</b>. <b>TCP Port</b> starts at 3037.",
      "On a Mac or iPad, <b>User Number</b> is the Eos user the app works as when it sends. It starts at 98. Use a number nobody else is working as.",
      "Click <b>Connect</b>. A green dot appears, with the show's name and what is in it: patch, cue lists, palettes, presets and macros. <b>Refresh</b> reads it again."])
+ h("Get From Eos")
+ '<p>Once connected, click <b>Choose What To Get</b>. Tick what you want and click <b>Add</b>. Nothing changes on Eos.</p>'
+ li(["<b>Fixtures</b> adds the patched fixtures to your show, with their channels and addresses. Check that each one is the right fixture and mode.",
      "<b>Reference</b> adds focus palettes, intensity palettes and presets to the Reference pages, ready to use in Rig Check cues. Open a list to take just some of them.",
      "<b>Numbers In Use</b> notes which palette, macro and cue list numbers are taken. A number of yours turns red when it would land on one. <b>Remove</b>, in Console (OSC), forgets them."])
+ note("<b>Try it on a spare show first.</b> Get From Eos only reads, but Send To Eos changes the show that is open on the console.")
)

P.append(
 h("Send To Eos")
+ '<p>Before anything is sent, the app shows you what will go, which numbers are free and which are already taken on Eos. It asks before it replaces anything. Palettes and cues are recorded in Blind.</p>'
+ '<h3>Palettes And Gels</h3>'
+ li(["Right-click a palette or a gel (touch and hold on iPad) and choose <b>Send To Eos</b>. Change the number if you want to, then click <b>Send</b>. If the number is taken, the button says <b>Replace On Eos</b>.",
      "For several at once, choose <b>Send All To Eos</b>, or on a Mac click <b>Send To Eos</b> at the bottom of the window. For the numbers already on Eos, choose <b>Skip</b> or <b>Replace On Eos</b>.",
      "Palettes are recorded By Type, so the channel shown beside each fixture type needs to be patched on Eos first. The app tells you if it isn't."])
+ '<h3>Presets, Focus And Intensity Palettes</h3>'
+ li(["Right-click one on its Reference page and choose <b>Send To Eos</b>. If it is already on Eos, <b>Rename On Eos</b> gives it your name."])
+ '<h3>Macros</h3>'
+ li(["Right-click a macro and choose <b>Send To Eos</b>. The app types it into the Macro Editor for you and checks how it reads afterwards."])
+ '<h3>Patch</h3>'
+ li(["In <b>Patch Overview</b>, click <b>Send To Eos</b>. The app lists the channels it will patch, with any it can't and why. Channels already patched on Eos are left alone. On iPhone, the button is on the Patch page."])
+ '<h3>Rig Check</h3>'
+ li(["In Rig Check, click <b>Send To Eos</b>. You see each cue list, how many cues it has, and whether its number is free.",
      "If the cues need channels or palettes that aren't on Eos yet, the app lists them and sends those first.",
      "<b>Values That Won't Be Sent</b> lists anything that can't go over OSC. <b>Stop</b> ends a send part of the way through."])
+ note("<b>Not everything can go over OSC yet</b>, including some beam palettes and some macro commands. The app says which. Use Export for those.")
)

P.append(
 h("Undo And Backups")
+ li(["<b>Undo</b> (⌘Z) takes back ticks, palette moves and names, channels, patching and Rig Check clears.",
      "A show is backed up when you open it and every fifteen minutes while it changes. The last ten are kept.",
      "To go back to one, choose <b>Revert To Backup</b> in the File menu on a Mac, or the show menu on iPad and iPhone. The show as it is now is backed up first.",
      "<b>Duplicate Show</b> saves a copy under a new name."])
+ h("Search Everything")
+ '<p>Press <b>⌘K</b> to search the app and go straight to what you find. <b>⌘F</b> searches the fixtures in your show.</p>'
+ h("Workflow Mode")
+ '<p>Workflow mode turns the sidebar into four steps: Add Fixtures, Review Palettes, Rig Check and Export. Press <b>⇧⌘M</b>, or choose <b>Workflow</b> in Settings.</p>'
+ h("Personality Wizard")
+ '<p>If a fixture has a parameter on the wrong channel, or is missing one, open its properties and use the <b>Personality Wizard</b>. Set which Eos parameter is on which DMX channel, its home value and its slots, then click <b>Use This Personality</b>. The change is kept with the show, and <b>Reset to Library / GDTF</b> undoes it.</p>'
)
P.append(
h("iPad And iPhone")
+ '<p>Genius Palette Pro also runs on iPad and iPhone, and needs iPadOS or iOS 17 or later. A show is the same file on all three, so you can share it from one device and open it on another.</p>'
+ '<h3>iPad</h3>'
+ fig("ipad.jpg", "The iPad in landscape: a rig check for one fixture, with Auto Rig Check and Send To Eos in the title bar.", "w55")
+ li(["The iPad has the same pages as the Mac, with the sidebar on the left and the title bar across the top. It works in landscape, portrait and Split View.",
      "Tap <b>Select</b> to pick several palettes or cues, then <b>Add</b> to add one at a time or <b>Range</b> to take everything between two taps. Tap <b>Done</b> to finish.",
      "Touch and hold a palette or fixture for its menu. Swipe a fixture in the sidebar to remove it.",
      "<b>Auto Rig Check</b> and <b>Send To Eos</b> are in the title bar of the Rig Check page. The show menu has Undo, Duplicate, backups and <b>Share Show</b>."])
+ '<h3>iPhone</h3>'
+ '<div class="side"><div>' + li(["The tabs along the bottom are <b>Show</b>, <b>Palettes</b>, <b>Rig Check</b>, <b>Patch</b> and <b>More</b>. More holds Macros, Archive and Settings.",
      "Rig Check has Auto Rig Check and the Cue List. Palettes has Preview, in the top right.",
      "Tap the show's name for Undo, Redo, Search, Duplicate, Revert To Backup and Share Show.",
      "<b>Add Fixtures</b> takes the Eos library and GDTF files, and <b>Archive</b> imports Eos ASCII files and Genius Palette Pro files from Files.",
      "Settings has <b>Console (OSC)</b>, to connect to Eos and use Get From Eos. <b>Send To Eos</b> sits at the bottom of the Palettes, Rig Check and Patch pages."])
+ '</div><div style="display:flex;gap:8px;flex:none"><img src="phone1.jpg" style="width:105px"><img src="phone2.jpg" style="width:105px"></div></div>'
+ '<h2 class="plain">Keeping In Touch</h2><p>Website: www.geniuspalette.app</p>'
+ '<p class="legal">Genius Palette Pro is an independent product. It is not affiliated with, endorsed by or sponsored by Electronic Theatre Controls, Inc. Eos is a trademark of Electronic Theatre Controls, Inc. GDTF is developed by MA Lighting, Robe and Vectorworks, who are not affiliated with this product. All other trademarks belong to their owners.</p>'
)

N = len(P)
css = """
@page{size:A4;margin:0}
*{box-sizing:border-box}
body{margin:0;font:12.5px/1.5 "Helvetica Neue",Helvetica,Arial,sans-serif;color:#222}
.page{width:210mm;height:297mm;padding:14mm 18mm 0;position:relative;overflow:hidden;page-break-after:always}
.page:last-child{page-break-after:auto}
.hd{display:flex;align-items:center;gap:12px;padding-bottom:9px;border-bottom:2px solid #e8920c;margin-bottom:14px}
.hd img{width:32px;height:32px;border-radius:7px}.hd b{font-size:20px;letter-spacing:-.3px}.hd span{margin-left:auto;color:#777;font-size:11px}
.ft{position:absolute;left:18mm;right:18mm;bottom:10mm;display:flex;justify-content:space-between;color:#888;font-size:10.5px;border-top:1px solid #ddd;padding-top:6px}
h2{font-size:16px;margin:16px 0 6px;display:flex;align-items:center;gap:9px;letter-spacing:-.2px}
h2 .n{background:#e8920c;color:#fff;border-radius:50%;width:21px;height:21px;display:inline-flex;align-items:center;justify-content:center;font-size:11.5px;font-weight:700;flex:none}
h2.plain{margin-top:20px}h3{font-size:13.5px;margin:12px 0 4px}
p{margin:5px 0}ul,ol{margin:5px 0;padding-left:20px}li{margin:3px 0}
ul li::marker{color:#e8920c}
figure{margin:10px 0}figure img{width:100%;border:1px solid #ddd;border-radius:4px;display:block}figure.w70{width:70%}figure.w55{width:55%}figure.w48{width:48%}figure.w75{width:75%}
figcaption{color:#777;font-size:10.5px;margin-top:4px}
.side{display:flex;gap:18px;align-items:flex-start}.side>div{flex:1}.side img{border:1px solid #ddd;border-radius:4px;flex:none}
.note{background:#fdf3e3;border-left:3px solid #e8920c;padding:7px 11px;margin:8px 0;border-radius:2px}
.legal{color:#777;font-size:10px}
"""
out = ["<!doctype html><meta charset=utf-8><title>Genius Palette Pro Instruction Manual</title><style>" + css + "</style>"]
for i, body in enumerate(P, 1):
    out.append(f'<div class="page"><div class="hd"><img src="icon.png"><b>Genius Palette Pro</b><span>Instruction Manual · Page {i} of {N}</span></div>{body}<div class="ft"><span>Genius Palette Pro</span><span>www.geniuspalette.app</span></div></div>')
open("manual.html", "w").write("".join(out))
print(N)
