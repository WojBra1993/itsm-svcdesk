---
lab6_blast_radius:
  postmortem_action: {bug: LAB4-03, commit: 01f38216a4a513d25f75989cd2df944c988cbd86}
---
<!-- ai-generated: 100% - Codex drafted the reasoning from the receipted SLO, the release implementation and its measurements. -->
# Blast radius

## Gate

Punktem odniesienia jest `slo.md` z oddanego Lab 3 pod tagiem `lab3/v1`. Zostało
w nim przyjęte okno 30 dni, dostępność 99% i 99% odpowiedzi do 200 ms. Test
profilu `wojbra1993` w Lab 3 dał 7 odpowiedzi 502 na 2400 zapytań (0,29%)
i p99 około 159 ms po stronie klienta. Budżety dostępności i czasu to po 1%.
Bramka porównuje z nimi odpowiednio burn rate 6 i 10, co daje granicę 6% 5xx
i 10% odpowiedzi wolniejszych od 200 ms. Wadliwy kandydat z błędami lub
opóźnieniami obejmuje swoim problemem co najmniej 30% wyszukiwań.

W rozgrzewce czterech prób Lab 6 checker zmierzył 4804 odpowiedzi stabilnej
wersji. Około 0,40% było 5xx i 0,06% przekroczyło 200 ms. Obie wartości są
poniżej połowy wybranego progu. W poprawnej próbie lustro zebrało około 611
obserwacji, etap 10% około 174, a etap 40% około 363. Checker potwierdził też
15 kolejnych pełnych przedziałów po 5 s z udziałem kandydata pomiędzy 1% a 60%.

Przy 40 zapytaniach na sekundę faza lustrzana przyjmuje około 720 kopii
w 18 s. Do przejścia tej fazy potrzeba co najmniej 240 obserwacji, z zapasem
względem 120 odpowiedzi, które kandydat może zwrócić przed zawieszeniem.
Etap 10% przez 45 s powinien dać około 180 obserwacji, a 40% przez 25 s
około 400. Każdy etap z ruchem użytkownika potrzebuje co najmniej 150
obserwacji. Przykładowo przy dokładnie 150 odpowiedziach próg przekracza
10 odpowiedzi 5xx albo 16 odpowiedzi powyżej 200 ms. Kolejne odczyty co 3 s
zwiększają szansę na uchwycenie zwykłych wahań. Warunek co najmniej 5 błędów
lub 10 wolnych odpowiedzi przy wczesnym odrzuceniu ogranicza reakcję na
pojedyncze odchylenia.

Prometheus zbiera próbki co 2 s. Całkowity licznik, 5xx i koszyk 200 ms
są odczytywane dla tego samego czasu i okna mieszczącego się w etapie.
`increase()` estymuje przyrost, więc obserwowane liczby mogą być ułamkowe.
Brak szeregu 5xx daje zero, o ile dostępne są licznik ruchu i koszyk czasu.
Niepełny pomiar uniemożliwia zaliczenie etapu. Dwa kolejne odczyty po
rozgrzaniu okna, z przepływem poniżej 35% oczekiwanej liczby zakończonych
zapytań w 10 s, kończą wydanie. To odpowiednio 140 obserwacji dla lustra
oraz 14 i 56 dla etapów 10% i 40%. Zawieszenie widać jako zatrzymanie
liczników wyszukiwania, nawet gdy zbieranie metryk i `/health` działają.

## Blast radius

Przybliżenie `c + R × w × q × D` liczy nieudane żądania użytkowników.
`R = 40/s` to ruch wejściowy, `w` to udział użytkowników obsługiwanych przez
kandydata, `q` to część jego zapytań, która kończy się niepowodzeniem,
a `D` to czas od pojawienia się dowodu do powrotu do 2.0.0. W fazie
lustrzanej kandydat dostaje kopie, lecz `w = 0` i koszt zebrania dowodu
od użytkowników `c = 0`. Nadal mogą pojawić się nieudane połączenia, jeśli
proxy lub wspólny kb-index zostaną przeciążone. Checker mierzy to niezależnie
od histogramu kandydata i odejmuje oszacowany udział zwykłych błędów
zależności od odpowiedzi 5xx kandydata.

| Próba | Zachowanie | Decyzja | Checker | c | w | q | D (s) | Model |
|---|---|---|---:|---:|---|---:|---:|---:|
| [rc.1](changes/20261127T051831Z-rc.1/run.json) | zawieszenie | rollback w lustrze | 0 | 0 | 0 | 1 po zawieszeniu | ≤15 | 0 |
| [rc.2](changes/20261127T052033Z-rc.2/run.json) | poprawny | promocja | 0 | 0 | 0 → 0,1 → 0,4 → 1 | 0 dodatkowych | — | 0 |
| [rc.3](changes/20261127T052302Z-rc.3/run.json) | opóźnienia | rollback w lustrze | 0 | 0 | 0 | ≈0,45 | ≤9 | 0 |
| [rc.4](changes/20261127T052408Z-rc.4/run.json) | błędy 5xx | rollback w lustrze | 1 | 0 | 0 | ≈0,42 | ≤10 | 0 |

W wierszach z rollbackiem czas od włączenia lustra do przywrócenia wag
stanowi górne przybliżenie `D`, odczytane z `run.log` z dokładnością do
sekundy. W rc.1 checker zobaczył 40 kopii obsłużonych przez kandydata.
Późniejsze dwa odczyty przepływu dały 0. W rc.3 i rc.4 wartości `q` są
przybliżeniami udziałów w chwili decyzji w Prometheusie. Wszystkie trzy
próby zwróciły użytkownikom wyłącznie odpowiedzi ze stabilnego obrazu.

W rc.4 jedno połączenie zakończyło się błędem transportu w przedziale
rozpoczynającym się 10 s od startu skryptu. Nie miało nagłówka wersji,
więc zwiększyło blast radius do 1. Na tej podstawie nie można przypisać
przyczyny do pojedynczej usługi. W rc.2 kandydat zwrócił jeden 5xx przy
oszacowanym przez checker poziomie czterech naturalnych błędów zależności.
Po korekcie i bez błędów transportu wynik to 0.

Bez lustra pełne zawieszenie przy 10% ruchu kosztowałoby około 4 nieudanych
zapytań na sekundę. Około 38 s opóźnienia reakcji przekroczyłoby limit 150.
Przy 40% ten sam limit wystarczyłby na około 9,4 s. Dlatego zanim kandydat
dostanie większy ruch, musi zakończyć co najmniej dwukrotność maksymalnej
liczby zapytań przed zawieszeniem w całkowicie lustrzanej fazie.

## Change classification

W tych próbach jest to zmiana standardowa o niskim ryzyku. Do stosu wchodzi
nowa wersja obrazu przy identycznej konfiguracji aplikacji. Ruch lustrzany
ogranicza pierwszą ekspozycję, a odczyt wag zwrotnie potwierdza przełączenie.
Stara wersja pracuje dalej. Niepomyślna próba przywraca `100/0/0` przez jedno
wywołanie API, bez zatrzymywania proxy ani bazy wiedzy.

Odczyty konfiguracji, Prometheusa i liczników kb-index są `read-only`.
Start kandydata i dopuszczenie kolejnego etapu, promocja lub rollback
są operacjami `closed-loop` w granicach opisanego planu. Procedurę, progi
i jej maksymalny zakres ustala się przed uruchomieniem. Zmiana wspólnej
zależności, konfiguracji odczytu monitoringu lub formatu danych miałaby inne
ryzyko i wymagałaby oceny jako zmiana normalna przed wypuszczeniem kandydata.

## Postmortem action

LAB4-03 we wnioskach z Lab 4 dotyczył sprawdzenia błędów i opóźnień usług
przed uznaniem incydentu za zamknięty. Alarm checkout ustąpił w nagraniu
przed końcem wszystkich objawów w zależnościach. Zmiana
`01f38216a4a513d25f75989cd2df944c988cbd86` dodaje do procesu wydania odczyt
liczników kb-index przed próbą i przy zamknięciu oraz sprawdzenie błędów
i opóźnienia ścieżki stabilnej w Prometheusie. Brak danych lub przekroczone
granice zatrzymują promocję. Po rollbacku wagi zostają przywrócone od razu,
a zapis kontroli wskazuje, kiedy potrzebny jest jeszcze pomiar jakości usługi.
Sekcja `Recovery check (LAB4-03)` w każdym `CHANGE.md` zawiera wartości z próby.
Przy rollbacku rc.1 stabilny histogram dał około 400 obserwacji bez
odpowiedzi 5xx oraz około 2,5 obserwacji powyżej 200 ms. Liczniki kb-index
wzrosły o 817 żądań i jeden błąd. W rc.2 przed promocją kontrola odnotowała
230 odpowiedzi stabilnej ścieżki bez 5xx i bez przekroczeń progu, a w
kb-index 14 błędów na 4484 żądania od rozpoczęcia zmiany.
Opóźnienie zależności widać w czasie całego wyszukiwania, a wkład samego
kb-index w ten czas pozostaje osobnym pytaniem. Jest to zastosowanie wniosku
do svcdesk i kb-index w tym środowisku, z własnymi dowodami dla tego stosu.
