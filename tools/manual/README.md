Source for docs/manual.pdf. Run `python3 make.py`, then print manual.html to A4 PDF with headless Chrome:

    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless --no-pdf-header-footer --print-to-pdf=../../docs/manual.pdf file://$PWD/manual.html
