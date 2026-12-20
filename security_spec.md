# ORBIT Firestore Security Specification

All Firestore access goes through the server (Admin SDK on Cloud Run), which is not governed by rules.
No client reads or writes Firestore directly, so `firestore.rules` is a single default-deny catch-all:

1. Every read and write from any client is denied (`allow read, write: if false;`).
2. The former `orbit_snapshots` / `admins` template collections and the owner e-mail rule were removed on 2026-12-20: nothing used them.
