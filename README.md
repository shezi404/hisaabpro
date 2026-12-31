# HisaabPro

Offline shop ledger for Pakistani kiryana & mobile shops. Roz ka hisaab, ab aasan.
Blueprint: `~/workspace/user/files/HisaabPro_Blueprint.docx` — all features mandatory, built in phases, versioned.

## v0.1.0 (Phase 1 foundation + Phase 2 core ledger)
- Onboarding: shop name, owner, shop type (kiryana/mobile/both), PIN (salted SHA-256 hash, PIN lock on open)
- Emerald theme matching approved mockup, Roman Urdu + English, big buttons
- SQLite local database (sqflite), fully offline, no account, no server
- Items/stock with units (pcs/kg/g/dozen/litre/packet), cost & sale price, low-stock alert
- Customers with credit limit, balance, health color (green/yellow/red)
- Quick Sale grid, Cash/Udhaar, customer required for udhaar, stock check + decrement in one transaction (rollback on any error)
- Customer detail: balance, timeline, payment received, reminder text
- Dashboard: today's sale, cash in hand, total udhaar, low stock, expense entry, undo last sale (stock restored, history kept)
- Audit history of every action; money stored as integer paisa only
- Unit tests for money math, sale totals, stock guard, health colors

## Later phases (per blueprint)
3 Stock/suppliers/barcode/Excel · 4 Reports/backup/profit · 5 Urdu voice entry (offline Whisper + confirmation card) · 6 Health score/promises/smart reminders · 7 Mobile module (IMEI/warranty/repairs/load wallet) · 8 Windows polish · 9 Hardening/pilot/release

## Run
```
flutter pub get
flutter test
flutter run
```

## v1.0.0 (All blueprint phases)
- Phase 3: Suppliers + supplier khata (maal liya/payment, stock auto-barhta hai), reorder list, barcode (manual/USB-scanner keyboard input, item se jorna), CSV import + CSV/Excel export
- Phase 4: Reports (sale, gross/net profit, kharchay, ghar kharcha alag, stock value, best sellers, dead stock), encrypted backup (.hpbackup text, PBKDF2 + encrypt-then-MAC; ghalat password par restore fail, half-restore impossible), restore aik transaction mein
- Phase 5: Urdu/Roman-Urdu voice pipeline — number parser (paanch sau, dhai sau, derh hazar, sawa/paune, lakh, Urdu script), intent detection, fuzzy naam matching, confirmation card (kabhi silent save nahi), corrections learning (aliases). NOTE: Whisper STT model is build mein bundled nahi; mic ki jagah boli baat likhen/keyboard voice-typing use karen, samajhne wala hissa poora offline hai
- Phase 6: Full health score (age, limit, broken promises), promises (wada kept/broken), reminder text templates (polite/firm/very polite), best reminder weekday
- Phase 7: Mobile module — IMEI stock + Luhn check, warranty lookup/sell, repair jobs (status board), used-phone khareed (seller record + warning), load wallet
- Phase 8: Windows/desktop polish in code — Ctrl+1..6 tab shortcuts, USB scanner keyboard input, bare buttons/high contrast
- Phase 9: Tests 23/23 (money, sale, voice parser/intent/matching, IMEI, CSV, encrypted backup, health, reminders), analyze 0 errors, DB v2 migration (v1 data safe), integer paisa, har write transaction/rollback
- Roles: Owner + Helper PIN (Settings), night closing (expected vs counted cash), audit history

### Honest limits
- Camera barcode scan aur Whisper offline STT model bundled nahi hain (native model size/licence); dono ke fallback maujood hain (manual/USB code, likhi hui voice baat) aur pipeline interfaces ready hain
- Backup file share-sheet ki jagah copy/paste text hai is build mein
- Drift/SQLCipher ki jagah sqflite + encrypted backup hai; PIN lock salted hash se hai
