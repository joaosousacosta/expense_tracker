# Importing a bank statement

Upload a CSV file under Import, say which columns hold the date, description and amount, review the rows and confirm. Try it with the invented [`sample-statement.csv`](sample-statement.csv).

## What it reads

- **Limits:** 1 MB, 2000 lines and 30 columns per file. Three statements waiting and 10 uploads per 10 minutes for each user.
- **Files:** `;`, `,` or tab between columns, in UTF-8 or Windows-1252.
- **Rows:** every line from the header on must have the same number of columns. One that doesn't, such as a line of totals, makes the app reject the whole file. A line of totals with the same number of columns is read as a row: without a date, it has an error and is left out.
- **Dates:** `yyyy-mm-dd`, or day first (`dd/mm/yyyy`, `dd-mm-yyyy`, `dd.mm.yyyy`), from 1970 to next year. Two-digit years are rejected.
- **Amounts:** `1.234,56` or `1,234.56`, in one signed column or in a debit and a credit column.

These are common conventions chosen for this project. They were not checked against any bank's documentation.

The number format is chosen once for the whole file. It is suggested when the values prove it: `1,000` alone doesn't, since it can be one or one thousand, so the app asks.

## How it works

1. **Upload.** The number of lines is checked before the file is parsed, because parsing a hostile file is slow. The app then looks for [the separator and the header](#finding-the-header), and stores the rows encrypted.
2. **Mapping.** Columns are guessed from their names, in English and Portuguese, or taken from the last file with the same headers.
3. **Preview.** Each row is worked out from the stored cells, the mapping and the rules every time the page is shown. A negative amount is an expense and a positive one is income.
4. **Review.** Every row needs a category. It comes from the first [rule](#rules) that matches, or is chosen by hand, one row at a time or for all that are missing one. Dates, amounts and descriptions can be corrected, and rows can be skipped.
5. **Confirm.** Every ready row becomes an entry, all or none. If the preview changed after it was opened, for example in another tab, nothing is written and the page asks for another look. Confirming twice adds nothing the second time. Rows with an error or without a category are left out.

After confirming, the statement's rows are deleted. One that is never confirmed can't be opened after 24 hours, and an hourly job deletes it. What stays is the column mapping, for the next file with the same headers, with a keyed hash that recognises them, the number of rows and the dates.

## Finding the header

The separator is the one that gives the most lines with a date and an amount. The header is the first line with the usual number of columns, or another one chosen from the first 30 lines that fit, counted from the first one with as many columns as the data. Empty lines are not counted. The header needs at least one line below it: the last line can't be chosen, and a file with nothing below its header is refused.

When the introduction is longer than the data, the usual number of columns is the introduction's. The header is then the first line of the last block of lines with the same number of columns. The file is refused if:

- that block has no line with a date and an amount;
- something above it looks like a row: a line with an amount that also has a date (such as a dated opening balance), something in its third column or later, or as many columns as the block;
- its first line looks like a row too, so there is no header.

A file is also refused when its only lines with a date and an amount are above the usual header.

Refusing is safer than leaving rows out without saying so, but the app can't always tell. A closing section with a dated total can be taken as the data when it has as many lines as the data or more, counting the header of each. Lines without an amount the app can read, or with a different number of columns and nothing after the second one, are not recognised as rows. Check the header row before going on.

## Rules

A rule gives a category to every description that contains its text. Case, accents and extra spaces don't matter. The first rule in the list wins, and the order can be changed. Each user can have 200. If the category is of the wrong kind for a row, such as an expense category on a refund, the row shows an error until another one is chosen.

## Rows left out by default

- **Already imported.** Rows are recognised by date, amount and description. Identical rows are counted, so two real purchases stay two.
- **Possibly recurring.** Rows with the same amount and kind as something a recurring entry posted within 3 days. This is a guess: it can miss a row, or mark the wrong one when there are several alike.
- **Maybe already recorded.** Rows with the same amount and kind as an entry typed in by hand within 3 days. The row shows that entry's description and date. The descriptions are not compared, because a bank's text is rarely what a person types. This is a guess too: a different purchase of the same amount is also left out. Each entry marks one row at most, and the closest dates are paired first, so one coffee typed in doesn't mark a week of them. What a recurring entry posted before it was deleted counts as typed in by hand.

Any of them can be included by hand. A row gets the first of these that fits, in this order.
