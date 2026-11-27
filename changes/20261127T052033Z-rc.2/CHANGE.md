---
lab6_change:
  id: CHG-20261127T052033Z
  candidate: "itsmlab.local/lab6-candidate:46f0d28c1ad0"
  stable: "ghcr.io/swasik/svcdesk-v2-seeded:2.0.0"
  strategy: canary
  change_type: standard
  risk: low
  rollback_plan: "Przywróć wagi Caddy do 100/0/0 w jednym wywołaniu API. Stabilna wersja 2.0.0 działa przez cały czas."
  started: 2026-11-27T05:20:33Z
  finished: 2026-11-27T05:22:07Z
  outcome: promoted
  reason: "Shadow and both weighted steps met the availability, latency, throughput and sample requirements"
  actions:
    - {at: 2026-11-27T05:20:33Z, action: "Read SLO parameters and the Compose routing configuration", autonomy: read-only}
    - {at: 2026-11-27T05:20:33Z, action: "Read the kb-index request and error counters before the release", autonomy: read-only}
    - {at: 2026-11-27T05:20:33Z, action: "Verify stable-only routing at weights 100/0/0 before replacing the canary", autonomy: closed-loop}
    - {at: 2026-11-27T05:20:34Z, action: "Start svcdesk-canary with the candidate while stable serves all requests", autonomy: closed-loop}
    - {at: 2026-11-27T05:20:37Z, action: "Start nginx shadow: stable answers users and candidate sees only mirrored copies", autonomy: closed-loop}
    - {at: 2026-11-27T05:20:46Z, action: "Read canary volume, 5xx and latency from Prometheus for shadow at 1795756845", autonomy: read-only}
    - {at: 2026-11-27T05:20:49Z, action: "Read canary volume, 5xx and latency from Prometheus for shadow at 1795756848", autonomy: read-only}
    - {at: 2026-11-27T05:20:53Z, action: "Read canary volume, 5xx and latency from Prometheus for shadow at 1795756852", autonomy: read-only}
    - {at: 2026-11-27T05:20:56Z, action: "Read canary volume, 5xx and latency from Prometheus for shadow at 1795756855", autonomy: read-only}
    - {at: 2026-11-27T05:20:56Z, action: "Shift to stable/candidate/shadow weights 90/10/0", autonomy: closed-loop}
    - {at: 2026-11-27T05:21:05Z, action: "Read canary volume, 5xx and latency from Prometheus for canary 10% at 1795756864", autonomy: read-only}
    - {at: 2026-11-27T05:21:08Z, action: "Read canary volume, 5xx and latency from Prometheus for canary 10% at 1795756867", autonomy: read-only}
    - {at: 2026-11-27T05:21:11Z, action: "Read canary volume, 5xx and latency from Prometheus for canary 10% at 1795756870", autonomy: read-only}
    - {at: 2026-11-27T05:21:14Z, action: "Read canary volume, 5xx and latency from Prometheus for canary 10% at 1795756873", autonomy: read-only}
    - {at: 2026-11-27T05:21:17Z, action: "Read canary volume, 5xx and latency from Prometheus for canary 10% at 1795756876", autonomy: read-only}
    - {at: 2026-11-27T05:21:20Z, action: "Read canary volume, 5xx and latency from Prometheus for canary 10% at 1795756879", autonomy: read-only}
    - {at: 2026-11-27T05:21:24Z, action: "Read canary volume, 5xx and latency from Prometheus for canary 10% at 1795756883", autonomy: read-only}
    - {at: 2026-11-27T05:21:27Z, action: "Read canary volume, 5xx and latency from Prometheus for canary 10% at 1795756886", autonomy: read-only}
    - {at: 2026-11-27T05:21:30Z, action: "Read canary volume, 5xx and latency from Prometheus for canary 10% at 1795756889", autonomy: read-only}
    - {at: 2026-11-27T05:21:33Z, action: "Read canary volume, 5xx and latency from Prometheus for canary 10% at 1795756892", autonomy: read-only}
    - {at: 2026-11-27T05:21:36Z, action: "Read canary volume, 5xx and latency from Prometheus for canary 10% at 1795756895", autonomy: read-only}
    - {at: 2026-11-27T05:21:39Z, action: "Read canary volume, 5xx and latency from Prometheus for canary 10% at 1795756898", autonomy: read-only}
    - {at: 2026-11-27T05:21:42Z, action: "Read canary volume, 5xx and latency from Prometheus for canary 10% at 1795756901", autonomy: read-only}
    - {at: 2026-11-27T05:21:42Z, action: "Shift to stable/candidate/shadow weights 60/40/0", autonomy: closed-loop}
    - {at: 2026-11-27T05:21:51Z, action: "Read canary volume, 5xx and latency from Prometheus for canary 40% at 1795756910", autonomy: read-only}
    - {at: 2026-11-27T05:21:54Z, action: "Read canary volume, 5xx and latency from Prometheus for canary 40% at 1795756913", autonomy: read-only}
    - {at: 2026-11-27T05:21:58Z, action: "Read canary volume, 5xx and latency from Prometheus for canary 40% at 1795756917", autonomy: read-only}
    - {at: 2026-11-27T05:22:01Z, action: "Read canary volume, 5xx and latency from Prometheus for canary 40% at 1795756920", autonomy: read-only}
    - {at: 2026-11-27T05:22:04Z, action: "Read canary volume, 5xx and latency from Prometheus for canary 40% at 1795756923", autonomy: read-only}
    - {at: 2026-11-27T05:22:07Z, action: "Read canary volume, 5xx and latency from Prometheus for canary 40% at 1795756926", autonomy: read-only}
    - {at: 2026-11-27T05:22:07Z, action: "Read stable search errors and latency and check kb-index counters before promotion", autonomy: read-only}
    - {at: 2026-11-27T05:22:07Z, action: "Promote candidate and verify Caddy weights 0/100/0", autonomy: closed-loop}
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

svcdesk-stable w ostatnich 10 s (estymacja z histogramu): 230 odpowiedzi, 0 odpowiedzi 5xx i 0 powyżej 0.2 s. Od początku zmiany kb-index obsłużył 4484 żądań. Licznik błędów wzrósł o 14.

Histogram stabilnej wersji pokazuje opóźnienie całego wyszukiwania, w tym
wywołania kb-index. Liczniki samej zależności pozwalają sprawdzić jej błędy.
Wpis opisuje zakres pomiaru dla svcdesk i kb-index w tym stosie. Wynik
przywrócenia wag trzeba odróżnić od potwierdzenia odzyskania jakości usługi.
