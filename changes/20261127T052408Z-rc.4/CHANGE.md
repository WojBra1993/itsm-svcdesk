---
lab6_change:
  id: CHG-20261127T052408Z
  candidate: "itsmlab.local/lab6-candidate:30e052c3c2e1"
  stable: "ghcr.io/swasik/svcdesk-v2-seeded:2.0.0"
  strategy: canary
  change_type: standard
  risk: low
  rollback_plan: "Przywróć wagi Caddy do 100/0/0 w jednym wywołaniu API. Stabilna wersja 2.0.0 działa przez cały czas."
  started: 2026-11-27T05:24:08Z
  finished: 2026-11-27T05:24:19Z
  outcome: rolled-back
  reason: "shadow: 5xx share 0.4161490683 exceeds 0.06 (108.69698674668668 / 261.1972368092023)"
  actions:
    - {at: 2026-11-27T05:24:08Z, action: "Read SLO parameters and the Compose routing configuration", autonomy: read-only}
    - {at: 2026-11-27T05:24:08Z, action: "Read the kb-index request and error counters before the release", autonomy: read-only}
    - {at: 2026-11-27T05:24:08Z, action: "Verify stable-only routing at weights 100/0/0 before replacing the canary", autonomy: closed-loop}
    - {at: 2026-11-27T05:24:08Z, action: "Start svcdesk-canary with the candidate while stable serves all requests", autonomy: closed-loop}
    - {at: 2026-11-27T05:24:09Z, action: "Start nginx shadow: stable answers users and candidate sees only mirrored copies", autonomy: closed-loop}
    - {at: 2026-11-27T05:24:18Z, action: "Read canary volume, 5xx and latency from Prometheus for shadow at 1795757057", autonomy: read-only}
    - {at: 2026-11-27T05:24:19Z, action: "Restore stable routing at weights 100/0/0: shadow: 5xx share 0.4161490683 exceeds 0.06 (108.69698674668668 / 261.1972368092023)", autonomy: closed-loop}
    - {at: 2026-11-27T05:24:19Z, action: "Read stable search errors and latency and check kb-index counters after rollback", autonomy: read-only}
---
# Change record

## Why this change type

To standardowa zmiana w środowisku laboratoryjnym. Zakres obejmuje wymianę
jednego obrazu przy identycznej konfiguracji obu wersji i z działającą wersją
2.0.0 w gotowości do przejęcia ruchu. Powtarzalna procedura zaczyna się od
kopii zapytań i dopuszcza dwa ograniczone etapy ruchu użytkowników, jeśli oba
wskaźniki i przepływ są poprawne. Zmiana konfiguracji wspólnej zależności,
migracja danych lub podwyższenie progów wymagałyby osobnej oceny i decyzji.

## Risk and what bounds it

Przy ruchu lustrzanym użytkownik otrzymuje odpowiedź ze stabilnej wersji.
Kopie zapytań też obciążają wspólny kb-index. Na pierwszym etapie 10%
kandydat obsługuje około 4 zapytań na sekundę. Przy zawieszeniu i reakcji
w 18 s może to kosztować około 72 odpowiedzi. Osobny próg przepływu chroni
przed pozostawieniem takiego kandydata w ruchu, gdy histogram przestaje rosnąć.
Granice błędów i opóźnień wynoszą 6 i 10
razy odpowiedni budżet błędów. Po niepowodzeniu skrypt odczytuje zwrotnie wagi
Caddy, by potwierdzić powrót ruchu do 2.0.0. Raport run.json pozwala sprawdzić,
ile nieudanych żądań rzeczywiście przypadło na zmianę.

## Recovery check (LAB4-03)

svcdesk-stable w ostatnich 10 s (estymacja z histogramu): 401.25 odpowiedzi, 1.25 odpowiedzi 5xx i 1.25 powyżej 0.2 s. Od początku zmiany kb-index obsłużył 623 żądań. Licznik błędów wzrósł o 1.

Histogram stabilnej wersji pokazuje opóźnienie całego wyszukiwania, w tym
wywołania kb-index. Liczniki samej zależności pozwalają sprawdzić jej błędy.
Wpis opisuje zakres pomiaru dla svcdesk i kb-index w tym stosie. Wynik
przywrócenia wag trzeba odróżnić od potwierdzenia odzyskania jakości usługi.
