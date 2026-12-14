# Fixtures

`library-before-engine/` is a library written by the Mac app as it was before its logic moved
into `AudiobookEngine` (commit 33c1318, 2026-12-10): two books, their `book.json` files and
stand-in audio files. The Mac self-test (`make test`) and `Tests/EngineTests` open it, write it
and close it, and compare every file byte for byte: a library a person already has must not
change by being opened. Don't regenerate it with newer code.
