"""Generate player_ratings.xlsx — TWO modes, per-club sheets.

Workbook layout:
  - README               instructions (read first)
  - Present - All Players
  - Legends - All Players
  - Present - <Club> x8  present-day squads (era 2020s)
  - Legends - <Club> x8  legend players only

Assistant-added players (from tools/pool_additions.json) appear at the
bottom of each club sheet and at the end of each master sheet with a
blank ID. Delete a row to filter that player out entirely.

Edit ONLY the yellow "Your Rating" column for current players.
To ADD a missed player: fill a blank row at the bottom of a club sheet
(Player, Nation, Pos required; Alt/Era/Value optional; PAC..PHY optional —
leave blank and they are generated from your rating + position).

Requires: pip install openpyxl
Usage:    py tools/generate_ratings_excel.py
Output:   gaffer_players_v3.xlsx (project root)
"""

import json
from pathlib import Path

from openpyxl import Workbook
from openpyxl.styles import Alignment, Border, Font, PatternFill, Side
from openpyxl.utils import get_column_letter
from openpyxl.worksheet.datavalidation import DataValidation

ROOT = Path(__file__).resolve().parent.parent
SEED = ROOT / "assets" / "data" / "seed.json"
OUT = ROOT / "gaffer_players_v3.xlsx"
ADDITIONS = ROOT / "tools" / "pool_additions.json"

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

BLANK_ROWS_PER_CLUB = 8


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


def write_sheet(ws, players, clubs_by_id, blank_template=None):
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

    def write_row(row_idx, values, is_blank=False):
        for col, value in enumerate(values, start=1):
            cell = ws.cell(row=row_idx, column=col, value=value)
            cell.font = Font(name="Calibri", size=11, color="191E1B")
            cell.border = BORDER
            if col == 9:
                cell.font = Font(name="Calibri", size=11, bold=True, color="191E1B")
                cell.alignment = Alignment(horizontal="center")
            if col == 10 or is_blank:
                cell.fill = INPUT_FILL
                if col == 10:
                    cell.alignment = Alignment(horizontal="center")
            elif row_idx % 2 == 0:
                cell.fill = ALT_FILL

    for row_idx, p in enumerate(players, start=2):
        club = clubs_by_id[p["club"]]
        write_row(row_idx, [
            p["id"], p["name"], club["name"], club.get("league", ""),
            p["nation"], p["era"], p["pos"], ", ".join(p.get("alt", [])),
            overall(p), None, *p["attrs"], p["value_m"],
            "Yes" if p.get("legend") else "",
        ])

    next_row = len(players) + 2
    if blank_template:
        for _ in range(BLANK_ROWS_PER_CLUB):
            write_row(next_row, blank_template, is_blank=True)
            next_row += 1

    last = next_row - 1
    if last >= 2:
        validation = DataValidation(
            type="whole", operator="between", formula1=40, formula2=99,
            allow_blank=True, showErrorMessage=True,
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
    all_players = sorted(seed["players"], key=lambda p: sort_key(p, club_rank))
    present_existing = [p for p in all_players if p["era"] == "2020s"]
    legends_existing = [p for p in all_players if p.get("legend")]

    additions_raw = json.loads(ADDITIONS.read_text(encoding="utf-8"))

    def converted(rows, legend_flag):
        out = []
        for name, club, pos, alt, nation, era, year, attrs, value in rows:
            out.append({
                "id": "",
                "name": name,
                "club": club,
                "pos": pos,
                "alt": alt,
                "nation": nation,
                "era": era,
                "year": year,
                "attrs": attrs,
                "value_m": value,
                "legend": legend_flag,
            })
        return out

    present = present_existing + converted(additions_raw.get("present", []), False)
    legends = legends_existing + converted(additions_raw.get("legends", []), True)

    wb = Workbook()
    readme = wb.active
    readme.title = "README"
    readme.sheet_properties.pageSetUpPr.fitToPage = True
    readme.column_dimensions["A"].width = 115
    lines = [
        ("GAFFER — PLAYER RATINGS & NEW PLAYERS (2 MODES)", 16, True),
        ("", 11, False),
        ("MODES:", 12, True),
        ("  Present Squads = current-era players only (era 2020s).", 11, False),
        ("  Legends Only   = legend-flagged players only, from any era.", 11, False),
        ("", 11, False),
        ("CHANGE A RATING:", 12, True),
        ("1. Type your new overall (40-99) in the yellow Your Rating column. Leave blank = keep current.", 11, False),
        ("2. Edit in All Players (master) OR the club sheets — the import merges everything by hidden ID.", 11, False),
        ("", 11, False),
        ("ADD A MISSED PLAYER:", 12, True),
        ("1. Assistant-added players sit at the BOTTOM of each club sheet (blank ID). Delete any row you want filtered out.", 11, False),
        ("2. To add your own: use the blank prefilled rows at the very bottom of a club sheet.", 11, False),
        ("2. Required: Player name, Nation, Pos (e.g. ST, CB, GK). Alt Pos optional (comma-separated).", 11, False),
        ("3. Era: Present sheet -> 2020s (prefilled). Legends sheet -> write his decade (e.g. 1990s, 2000s, 2010s).", 11, False),
        ("4. Your Rating is REQUIRED for new players. PAC/SHO/PAS/DRI/DEF/PHY and Value are optional —", 11, False),
        ("   leave them blank and they are generated from your rating + position.", 11, False),
        ("5. Do not rename existing players or delete rows. Do not touch hidden column A (ID).", 11, False),
        ("", 11, False),
        ("When done, send this exact file back. Ratings + new players go into the game database.", 11, False),
    ]
    for i, (text, size, bold) in enumerate(lines, start=1):
        cell = readme.cell(row=i, column=1, value=text)
        cell.font = Font(name="Calibri", size=size, bold=bold, color="191E1B")
        cell.alignment = Alignment(wrap_text=True, vertical="top")

    def blank_template(club, mode):
        return [
            None, None, club["name"], club.get("league", ""), None,
            "2020s" if mode == "present" else None,
            None, None, None, None, None, None, None, None, None, None, None,
            "Yes" if mode == "legends" else "",
        ]

    for mode_name, pool in [("Present", present), ("Legends", legends)]:
        master = wb.create_sheet(f"{mode_name} - All Players")
        write_sheet(master, pool, clubs_by_id)
        mode_key = "present" if mode_name == "Present" else "legends"
        for club in clubs:
            ws = wb.create_sheet(f"{mode_name} - {club['name']}"[:31])
            write_sheet(
                ws,
                [p for p in pool if p["club"] == club["id"]],
                clubs_by_id,
                blank_template=blank_template(club, mode_key),
            )

    wb.properties.title = "Gaffer — Player Ratings (Present + Legends)"
    wb.properties.creator = "Gaffer"
    wb.save(OUT)
    print(f"wrote {OUT}: present={len(present)} legends={len(legends)} sheets={len(wb.sheetnames)}")
    for club in clubs:
        cp = sum(1 for p in present if p["club"] == club["id"])
        cl = sum(1 for p in legends if p["club"] == club["id"])
        print(f"  {club['name']}: present={cp} legends={cl}")


if __name__ == "__main__":
    main()
