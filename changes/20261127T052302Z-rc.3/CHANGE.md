---
lab6_change:
  id: CHG-20261127T052302Z
  candidate: "itsmlab.local/lab6-candidate:3142657cda5d"
  stable: "ghcr.io/swasik/svcdesk-v2-seeded:2.0.0"
  strategy: canary
  change_type: standard
  risk: low
  rollback_plan: "Przywróć wagi Caddy do 100/0/0 w jednym wywołaniu API. Stabilna wersja 2.0.0 działa przez cały czas."
  started: 2026-11-27T05:23:02Z
  finished: 2026-11-27T05:23:13Z
  outcome: rolled-back
  reason: "shadow: slow share 0.4525901794 exceeds 0.1 (122.3641667 / 270.3641666666667)"
  actions:
    - {at: 2026-11-27T05:23:03Z, action: "Read SLO parameters and the Compose routing configuration", autonomy: read-only}
    - {at: 2026-11-27T05:23:03Z, action: "Read the kb-index request and error counters before the release", autonomy: read-only}
    - {at: 2026-11-27T05:23:03Z, action: "Verify stable-only routing at weights 100/0/0 before replacing the canary", autonomy: closed-loop}
    - {at: 2026-11-27T05:23:03Z, action: "Start svcdesk-canary with the candidate while stable serves all requests", autonomy: closed-loop}
    - {at: 2026-11-27T05:23:04Z, action: "Start nginx shadow: stable answers users and candidate sees only mirrored copies", autonomy: closed-loop}
    - {at: 2026-11-27T05:23:13Z, action: "Read canary volume, 5xx and latency from Prometheus for shadow at 1795756992", autonomy: read-only}
    - {at: 2026-11-27T05:23:13Z, action: "Restore stable routing at weights 100/0/0: shadow: slow share 0.4525901794 exceeds 0.1 (122.3641667 / 270.3641666666667)", autonomy: closed-loop}
    - {at: 2026-11-27T05:23:13Z, action: "Read stable search errors and latency and check kb-index counters after rollback", autonomy: read-only}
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

svcdesk-stable w ostatnich 10 s (estymacja z histogramu): 400.0500062507814 odpowiedzi, 0 odpowiedzi 5xx i 2.500312539 powyżej 0.2 s. Od początku zmiany kb-index obsłużył 780 żądań. Licznik błędów wzrósł o 0.

Histogram stabilnej wersji pokazuje opóźnienie całego wyszukiwania, w tym
wywołania kb-index. Liczniki samej zależności pozwalają sprawdzić jej błędy.
Wpis opisuje zakres pomiaru dla svcdesk i kb-index w tym stosie. Wynik
przywrócenia wag trzeba odróżnić od potwierdzenia odzyskania jakości usługi.
