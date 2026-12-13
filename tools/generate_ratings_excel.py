"""Generate player_ratings.xlsx from assets/data/seed.json.

Workbook layout:
  - README           instructions
  - All Players      master sheet (187 players)
  - <Club> x8        one sheet per club

Edit ONLY the yellow "Your Rating" column. Leave it blank if unchanged.
Import merges every sheet by hidden Player ID (club sheets win on conflict).

Requires: pip install openpyxl
Usage:    py tools/generate_ratings_excel.py
Output:   player_ratings.xlsx (project root)
"""

import json
from pathlib import Path

from openpyxl import Workbook
from openpyxl.styles import Alignment, Border, Font, PatternFill, Side
from openpyxl.utils import get_column_letter
from openpyxl.worksheet.datavalidation import DataValidation

ROOT = Path(__file__).resolve().parent.parent
SEED = ROOT / "assets" / "data" / "seed.json"
OUT = ROOT / "player_ratings.xlsx"

WEIGHTS = {
    "GK": [0.05, 0.00, 0.15, 0.05, 0.55, 0.20],
    "RB": [0.18, 0.02, 0.16, 0.12, 0.38, 0.14],
    "CB": [0.08, 0.02, 0.12, 0.04, 0.56, 0.18],
    "LB": [0.18, 0.02, 0.16, 0.12, 0.38, 0.14],
    "CDM": [0.08, 0.08, 0.24, 0.12, 0.36, 0.12],
    "CM": [0.12, 0.12, 0.30, 0.18, 0.16, 0.12],
    "CAM": [0.14, 0.16, 0.30, 0.28, 0.06, 0.06],
    "LW": [0.28, 0.18, 0.16, 0.26, 0.03, 0.09],
    "ST": [0.20, 0.36, 0.10, 0.18, 0.02, 0.14],
    "RW": [0.28, 0.18, 0.16, 0.26, 0.03, 0.09],
}
POS_ORDER = ["GK", "LB", "CB", "RB", "CDM", "CM", "CAM", "LW", "ST", "RW"]

HEADER_FILL = PatternFill("solid", fgColor="191E1B")
HEADER_FONT = Font(name="Calibri", bold=True, color="F2F1E9", size=11)
INPUT_FILL = PatternFill("solid", fgColor="FFF2CC")
INPUT_HEADER_FILL = PatternFill("solid", fgColor="C6F36B")
ALT_FILL = PatternFill("solid", fgColor="F2F2F2")
THIN = Side(style="thin", color="BFBFBF")
BORDER = Border(left=THIN, right=THIN, top=THIN, bottom=THIN)

COLUMNS = [
    ("ID", 2, True),
    ("Player", 24, False),
    ("Club", 18, False),
    ("League", 16, False),
    ("Nation", 14, False),
    ("Era", 10, False),
    ("Pos", 8, False),
    ("Alt Pos", 14, False),
    ("Rating", 11, False),
    ("Your Rating", 13, False),
    ("PAC", 7, False),
    ("SHO", 7, False),
    ("PAS", 7, False),
    ("DRI", 7, False),
    ("DEF", 7, False),
    ("PHY", 7, False),
    ("Value €m", 11, False),
    ("Legend", 9, False),
]


def overall(player):
    w = WEIGHTS.get(player["pos"], WEIGHTS["CM"])
    return round(sum(a * b for a, b in zip(w, player["attrs"])))


def sort_key(player, club_rank):
    return (
        club_rank[player["club"]],
        POS_ORDER.index(player["pos"]) if player["pos"] in POS_ORDER else 99,
        -overall(player),
        player["name"],
    )


def write_sheet(ws, players, clubs_by_id):
    for idx, (title, width, hidden) in enumerate(COLUMNS, start=1):
        letter = get_column_letter(idx)
        ws.column_dimensions[letter].width = width
        ws.column_dimensions[letter].hidden = hidden

    for col, (title, _, _) in enumerate(COLUMNS, start=1):
        cell = ws.cell(row=1, column=col, value=title)
        cell.font = HEADER_FONT
        cell.alignment = Alignment(horizontal="center", vertical="center")
        cell.border = BORDER
        cell.fill = INPUT_HEADER_FILL if title == "Your Rating" else HEADER_FILL
        if title == "Your Rating":
            cell.font = Font(name="Calibri", bold=True, color="101311", size=11)

    for row_idx, p in enumerate(players, start=2):
        club = clubs_by_id[p["club"]]
        values = [
            p["id"],
            p["name"],
            club["name"],
            club.get("league", ""),
            p["nation"],
            p["era"],
            p["pos"],
            ", ".join(p.get("alt", [])),
            overall(p),
            None,
            *p["attrs"],
            p["value_m"],
            "Yes" if p.get("legend") else "",
        ]
        for col, value in enumerate(values, start=1):
            cell = ws.cell(row=row_idx, column=col, value=value)
            cell.font = Font(name="Calibri", size=11, color="191E1B")
            cell.border = BORDER
            if col == 9:
                cell.font = Font(name="Calibri", size=11, bold=True, color="191E1B")
                cell.alignment = Alignment(horizontal="center")
            if col == 10:
                cell.fill = INPUT_FILL
                cell.alignment = Alignment(horizontal="center")
            elif row_idx % 2 == 0:
                cell.fill = ALT_FILL

    if players:
        last = len(players) + 1
        validation = DataValidation(
            type="whole",
            operator="between",
            formula1=40,
            formula2=99,
            allow_blank=True,
            showErrorMessage=True,
            errorTitle="Rating out of range",
            error="Please enter a whole number between 40 and 99, or leave blank.",
            promptTitle="Your Rating",
            prompt="Type your new overall rating (40-99), or leave blank to keep the current one.",
            showInputMessage=True,
        )
        ws.add_data_validation(validation)
        validation.add(f"J2:J{last}")

    ws.auto_filter.ref = f"A1:R{len(players) + 1}"
    ws.freeze_panes = "A2"
    ws.sheet_properties.pageSetUpPr.fitToPage = True


def main():
    seed = json.loads(SEED.read_text(encoding="utf-8"))
    clubs = seed["clubs"]
    clubs_by_id = {c["id"]: c for c in clubs}
    club_rank = {c["id"]: i for i, c in enumerate(clubs)}
    players = sorted(seed["players"], key=lambda p: sort_key(p, club_rank))

    wb = Workbook()

    readme = wb.active
    readme.title = "README"
    readme.sheet_properties.pageSetUpPr.fitToPage = True
    readme.column_dimensions["A"].width = 110
    lines = [
        ("GAFFER — PLAYER RATINGS REVIEW", 16, True),
        ("", 11, False),
        ("How to use this file:", 12, True),
        ("1. Edit ONLY the yellow column:  Your Rating", 11, False),
        ("2. Type your new overall rating (40-99). Leave it BLANK if the current rating is fine.", 11, False),
        ('3. You may edit in the "All Players" sheet OR in the club sheets — same players, your choice.', 11, False),
        ("4. Do not rename players, do not delete rows, and do not touch the hidden ID column A.", 11, False),
        ("5. Current Rating (column I) is what the game shows today. PAC-SHO-PAS-DRI-DEF-PHY are shown for reference.", 11, False),
        ("6. When done, send this exact file back. Ratings will be applied to the game pool.", 11, False),
        ("", 11, False),
        ("Note: overall ratings are derived from the six attributes. When you give a new rating,", 11, False),
        ("the attributes are adjusted to hit it while keeping each player's style (e.g. pace merchants stay pacey).", 11, False),
    ]
    for i, (text, size, bold) in enumerate(lines, start=1):
        cell = readme.cell(row=i, column=1, value=text)
        cell.font = Font(name="Calibri", size=size, bold=bold, color="191E1B")
        cell.alignment = Alignment(wrap_text=True, vertical="top")

    master = wb.create_sheet("All Players")
    write_sheet(master, players, clubs_by_id)

    for club in clubs:
        ws = wb.create_sheet(club["name"][:31])
        club_players = [p for p in players if p["club"] == club["id"]]
        write_sheet(ws, club_players, clubs_by_id)

    wb.properties.title = "Gaffer — Player Ratings"
    wb.properties.creator = "Gaffer"
    wb.save(OUT)
    print(f"wrote {OUT} ({len(players)} players, {len(wb.sheetnames)} sheets)")


if __name__ == "__main__":
    main()
