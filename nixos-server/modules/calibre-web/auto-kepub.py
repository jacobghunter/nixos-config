"""Give every EPUB in the Calibre library a KEPUB, so a Kobo's first sync works.

Usage: auto-kepub.py LIBRARY APP_DB   (kepubify and calibredb must be on PATH)

See calibre-web.nix for why and for what starts this.
"""

import os
import sqlite3
import subprocess
import sys
import tempfile

# (book id, folder, file name without extension) for books with an EPUB only.
PENDING = """
    SELECT b.id, b.path, d.name
    FROM books b JOIN data d ON d.book = b.id
    WHERE d.format = 'EPUB'
      AND b.id NOT IN (SELECT book FROM data WHERE format = 'KEPUB')
    ORDER BY b.id
"""


def query(db, sql):
    con = sqlite3.connect(f"file:{db}?mode=ro", uri=True, timeout=60)
    try:
        return con.execute(sql).fetchall()
    finally:
        con.close()


def convert(library, app_db, book_id, epub):
    with tempfile.TemporaryDirectory() as tmp:
        built = os.path.join(tmp, "book.kepub.epub")
        subprocess.run(["kepubify", "-o", built, epub], check=True)
        # calibre goes by the last extension, and calibre-web wants "KEPUB".
        kepub = os.path.join(tmp, "book.kepub")
        os.rename(built, kepub)
        # --dont-replace: calibre-web may have converted it meanwhile.
        subprocess.run(
            [
                "calibredb",
                "add_format",
                f"--with-library={library}",
                "--dont-replace",
                str(book_id),
                kepub,
            ],
            check=True,
        )

    # If a Kobo synced before the KEPUB existed, it was only offered the EPUB.
    # Forget that sync so the next one offers the KEPUB - calibre-web does the
    # same after its own conversions (cps/tasks/convert.py).
    con = sqlite3.connect(f"file:{app_db}?mode=rw", uri=True, timeout=60)
    try:
        with con:
            con.execute("DELETE FROM kobo_synced_books WHERE book_id = ?", (book_id,))
    finally:
        con.close()


def main(library, app_db):
    tried = set()
    failed = []
    # Look again after each batch: systemd ignores database changes made while
    # this is running, so a book added in the meantime wouldn't start a new run.
    while True:
        books = [
            b
            for b in query(os.path.join(library, "metadata.db"), PENDING)
            if b[0] not in tried
        ]
        if not books:
            break
        for book_id, folder, name in books:
            tried.add(book_id)
            print(f"converting book {book_id}: {name}", flush=True)
            try:
                epub = os.path.join(library, folder, f"{name}.epub")
                convert(library, app_db, book_id, epub)
            except (OSError, sqlite3.Error, subprocess.CalledProcessError) as e:
                # One broken EPUB must not hold up the rest.
                print(f"book {book_id} failed: {e}", file=sys.stderr, flush=True)
                failed.append(book_id)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1], sys.argv[2]))
