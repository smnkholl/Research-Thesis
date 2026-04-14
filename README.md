# Vergleich physikbasierter, datengetriebener und hybrider Fahrzeugmodelle zur prädiktiven Zustandsschätzung

MATLAB-Framework zum systematischen Vergleich von physikalischen, rein datengetriebenen und hybriden Fahrzeugmodellen auf echten Rollenprüfstandsdaten. Entstanden im Rahmen einer Forschungsarbeit am Institut für Fahrzeugtechnik (IFS) der Universität Stuttgart.

## Überblick

Das Framework trainiert und evaluiert **20 Modellvarianten** auf identischer Datenbasis und unter identischen Bedingungen. Ziel ist ein fairer Vergleich der Modellklassen hinsichtlich Vorhersagegüte, Robustheit und Rechenaufwand bei autoregressiver Prädiktion über einen Horizont von 2 s.

Modellklassen:

| Klasse | Variante | Beschreibung |
|---|---|---|
| Physik | STM | Einspurmodell (Single-Track), tanh-Reifen |
| Physik | DTM | Zweispurmodell (Double-Track, 4 Räder), tanh-Reifen |
| AI-Only | GRU / LSTM / NARX | Rein datengetriebene Netze, lernen den nächsten Zustand direkt |
| Hybrid STM | GRU / LSTM / NARX | STM + gelerntes Residuum (geklippt, gedämpft) |
| Hybrid DTM | GRU / LSTM / NARX | DTM + gelerntes Residuum (geklippt, gedämpft) |

Jedes Netz existiert in zwei Trainings-Varianten: `raw` (ungefilterte Targets) und `smo` (gleitender Mittelwert). Das ergibt in Summe 2 Physikmodelle + 3×2 AI-Only + 3×2 Hybrid-STM + 3×2 Hybrid-DTM = **20 Varianten**.

## Struktur der Pipeline

Das Framework ist in vier aufeinanderfolgende MATLAB-Skripte aufgeteilt:

```
V6_Phase1_DataPhysics.m   -> Daten laden + Physik-Rollouts (STM, DTM)
V6_Phase2_Training.m      -> Training der bis zu 18 Netze
V6_Phase3_AIRollouts.m    -> Autoregressive Rollouts aller Netze (resume-fähig)
V6_Phase4_Evaluation_v4.m -> Metriken + alle Plots + CSV-Export
```

Die Phasen kommunizieren über MAT-Dateien. Jede Phase liest automatisch die jeweils neueste Datei der Vorphase.

## Datengrundlage

### Erwartete Eingangsdaten

Drei Excel-Dateien aus einem Rollenprüfstandsversuch, aufgenommen unter gleichbleibenden Bedingungen mit einem Lenkroboter (Rohabtastrate 1024 Hz):

| Datei | Zweck |
|---|---|
| `Data_Run0.xlsx` | Trainingsdatensatz |
| `Data_Run1.xlsx` | Validierungsdatensatz (nicht genutzt für Hyperparametertuning) |
| `Data_Run2.xlsx` | Testdatensatz (ausschließlich zur Evaluation) |

Die strikte Trennung verhindert Informationsleckage. Es findet bewusst **kein** Hyperparametertuning statt, um die Modelle nicht ungleichmäßig gegeneinander zu optimieren.

### Erwartete Spalten

Die Spaltennamen sind in `V6_Phase1_DataPhysics.m` im Struct `col` definiert und entsprechen den Kanalbezeichnungen des IFS-Prüfstands:

**Pflichtspalten:**
- `SI Road Load Longitudinal Velocity` → v<sub>x</sub>
- `SI Road Load Lateral Velocity` → v<sub>y</sub>
- `SI Road Load Yaw Velocity` → r (Gierrate)
- `Drive Robot AP Steer Feedback` → δ<sub>SW</sub> (Lenkradwinkel)

**Optionale Spalten (werden toleriert, falls fehlend):**
- `CGR CG X Accel`, `CGR CG Y Accel` → a<sub>x</sub>, a<sub>y</sub>
- `CGR Yaw Moment`, `CGR Yaw Accel` → M<sub>z</sub>, ω̇
- `CGR X Force`, `CGR Y Force` → F<sub>x</sub>, F<sub>y</sub>
- `SI FR_Radgeschw_VL/VR/HL/HR` → radindividuelle Geschwindigkeiten

Die Rohdaten werden als `.xlsx` eingelesen. Komma als Dezimaltrennzeichen wird automatisch korrigiert. Bei v<sub>x</sub>, v<sub>y</sub>, r wird keine Einheitenumrechnung vorgenommen; bei δ und r wird per 99%-Perzentil-Heuristik automatisch erkannt, ob die Werte in Grad vorliegen, und gegebenenfalls nach Radiant konvertiert.

Positionsdaten (x, y, ψ) werden innerhalb von Phase 1 aus den Messgrößen rekonstruiert, da der Prüfstand keine Positionsmessung liefert.

## Konfiguration

Alle einzustellenden Parameter sind am Kopf von Phase 1 versammelt.

### Abtastrate

Die Zielabtastrate wird über den Downsampling-Faktor gewählt:

```matlab
ds_factor = 8;   % 4 -> 256 Hz, 8 -> 128 Hz, 16 -> 64 Hz, 32 -> 32 Hz
```

Die gewählte Rate gilt einheitlich für Training und Auswertung. Für den kompletten Cross-Rate-Vergleich müssen alle vier Raten nacheinander durchlaufen werden.

### Pfade

In jedem Phase-Skript ist `project_root` einzustellen:

```matlab
project_root = "your_root";
```

Erwartete Unterordner:

```
<project_root>/
├── 01_Data/your_dataset/         % Data_Run0/1/2.xlsx
├── 03_Results/                   % MAT-Dateien, CSVs, Plots (wird angelegt)
```

### Fahrzeugparameter

Die Fahrzeugparameter (Masse, Trägheit, Achsabstände, Spurweite, Reifensteifigkeiten, Lenkübersetzungen) sind in Phase 1 im Struct `par` hinterlegt und werden unverändert übernommen. Sie stammen aus bekannten Fahrzeugdaten. Es findet bewusst **keine** Parameteroptimierung auf den Messdaten statt.

### KI-Hyperparameter

Ein einheitlicher Satz an Hyperparametern wird für alle Netze verwendet:

| Parameter | Wert | Bedeutung |
|---|---|---|
| `hidden` | 128 | versteckte Einheiten pro Schicht |
| `layers` | 2 | Anzahl Schichten |
| `dropout` | 0.2 | Dropout zwischen Schichten |
| `epochs` | 40 | Trainingsepochen |
| `lr` | 1e-3 | initiale Lernrate (Adam) |
| `lr_drop` | 10 | LR halbiert sich alle N Epochen |
| `smooth_w` | 51 | Fenster für Smooth-Targets |
| `alpha` | 0.10 | Dämpfung der Residualkorrektur |
| `clip_vx/vy/r` | 0.20 / 0.20 / 0.10 | Clipping-Grenzen für das Residuum |

## Ausführung

Schritte nacheinander aus MATLAB starten:

```matlab
V6_Phase1_DataPhysics      % ~ Sekunden bis wenige Minuten
V6_Phase2_Training         % Stunden (hängt von Architektur und Rate ab)
V6_Phase3_AIRollouts       % Stunden; resume-fähig, einfach neu starten
V6_Phase4_Evaluation_v4    % Minuten
```

**Resume in Phase 3:** Jedes Modell wird sofort nach dem Rollout als eigene Datei `Phase3_<Modellname>.mat` gespeichert, der RAM wird freigegeben. Bei Absturz oder manuellem Stop einfach das Skript erneut starten — bereits vorhandene Modelle werden übersprungen.

**Phase 4** erwartet eine Ordnerstruktur mit `Full_Run_<Hz>Hz`-Unterordnern pro Abtastrate. Für den Cross-Rate-Vergleich müssen alle Raten (32, 64, 128, 256 Hz) vorab komplett durchgelaufen sein.

## Ausgaben

Phase 4 erzeugt pro Abtastrate einen Ordner `Phase4_<Hz>Hz/` mit folgenden CSVs:

| Datei | Inhalt |
|---|---|
| `Metriken_Alle.csv` | RMSE, MAE, R², 95%-CI pro Modell × Zustand × Checkpoint |
| `Ranking.csv` | Avg_RMSE und Avg_R² bei t = 2 s, sortiert |
| `Timing.csv` | Rechenzeit-Statistik (min / p25 / median / avg / p75 / max / std) |
| `Lag.csv` | Kreuzkorrelations-Lag + Korrelationskoeffizient |
| `LagKorrektur.csv` | Phasen- vs. Amplitudenfehler (Lag-korrigierter RMSE) |
| `mStep_RMSE.csv` | RMSE-Verlauf über den gesamten Horizont |
| `FDE.csv` | Final Displacement Error (x, y) |
| `RawVsSmooth.csv` | Δ-Tabelle raw vs. smo |
| `Paarvergleiche.csv` | gezielte Modellpaar-Vergleiche |

Plots (PDF, PNG bei 300 dpi, SVG — jeweils mit und ohne Legende) liegen unter:

```
data/img/<Hz>Hz/           % Anhangsplots C.1–C.21 pro Rate
data/img/<Hz>Hz/legacy/    % zusätzliche Legacy-Plots
data/img/Kap_6_Plots/      % Kapitel-6-Plots (Referenzrate 128 Hz)
data/img/vergleiche/       % Cross-Rate-Vergleiche C.22–C.24
```

## Zentrale Ergebnisse (128 Hz, Testdatensatz Data_Run2)

Mittlerer RMSE (`Avg_RMSE`) über die primären Zustandsgrößen v<sub>x</sub>, v<sub>y</sub>, ω bei t = 2 s:

| Rang | Modell | Klasse | Avg_RMSE | Avg R² |
|---:|---|---|---:|---:|
| 1 | DTM_LSTM_raw | Hybrid (raw) | 0.02004 | 0.947 |
| 2 | STM_LSTM_raw | Hybrid (raw) | 0.02008 | 0.947 |
| 3 | STM_GRU_raw | Hybrid (raw) | 0.02050 | 0.945 |
| … | … | … | … | … |
| 7 | STM | Physik | 0.02121 | 0.940 |
| 8 | DTM | Physik | 0.02122 | 0.940 |
| … | … | … | … | … |
| 15 | AIOnly_LSTM_raw | AI-Only (raw) | 0.05549 | 0.610 |
| … | … | … | … | … |
| 20 | AIOnly_NARX_smo | AI-Only (smo) | 0.06619 | 0.430 |

Kernbeobachtungen:

- Hybride Modelle mit Raw-Training belegen die Ränge 1–6 und verbessern beide Physikmodelle systematisch um 5–6 % RMSE.
- Rein datengetriebene Modelle (AI-Only) liegen deutlich hinter den physikalischen Ansätzen und zeigen eine Fehlerakkumulation über den Horizont.
- Smooth-Training verschlechtert die Vorhersagegüte um 82–194 %, bedingt durch phasenverschobenen Lag in den geglätteten Targets. Das Glättungsfenster in Samples ist zudem nicht frequenzinvariant über verschiedene Abtastraten hinweg.

## Anforderungen

- MATLAB R2023b oder neuer
- Deep Learning Toolbox (für `gruLayer`, `lstmLayer`, `convolution1dLayer`, `trainNetwork`)
- Statistics and Machine Learning Toolbox (für `chi2inv`, `prctile`)
- Lesezugriff auf die drei Excel-Dateien im Dataset-Ordner

GPU ist nicht zwingend erforderlich, beschleunigt das Training aber deutlich.

## Anpassung an eigene Daten

Das Framework ist anwendungsneutral und nicht an einen spezifischen Datensatz gebunden. Für einen anderen Datensatz genügt:

1. Drei Excel-Dateien mit den oben gelisteten Spalten bereitstellen.
2. Spaltenbezeichner im `col`-Struct in Phase 1 anpassen, falls die Kanäle anders heißen.
3. Fahrzeugparameter in `par` ersetzen.
4. Pfade (`project_root`, `dataset`) aktualisieren.

Alles Weitere (Rollout-Logik, Trainingsprozedur, Metriken, Plots) läuft unverändert.

## Lizenz / Hinweis

Dieses Framework entstand im Rahmen einer wissenschaftlichen Arbeit am Institut für Fahrzeugtechnik der Universität Stuttgart. Verwendung und Weiterentwicklung außerhalb dieses Kontexts bitte mit dem Autor abstimmen.