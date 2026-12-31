# Willkommen bei ghostWriter Markdown

Mit ghostWriter Markdown schreibst du Notizen, Artikel, Listen, Dokumentation und alles, was du in Worte fassen möchtest, als reinen Text.

Markdown gibt deinem Text mit wenigen gewöhnlichen Zeichen Struktur. Deine Dokumente bleiben als einfacher Text lesbar. Mit «Rendern» kannst du jederzeit die fertige Formatierung ansehen.

Dieses Dokument gehört dir. Lies es, bearbeite es oder dupliziere es, bevor du experimentierst.

## Einen neuen Absatz beginnen

Drücke zweimal die Eingabetaste, um einen neuen Absatz zu beginnen. Zwischen den Absätzen bleibt eine Leerzeile. Ein einzelner Zeilenumbruch setzt beim Rendern oder Exportieren normalerweise denselben Absatz fort.

```markdown
Dies ist der erste Absatz.

Dies ist der zweite Absatz.
```

Die Leerzeile trennt die beiden Absätze. Zwei Leerzeilen sind nicht nötig.

## Markdown in einer Minute

Ein Markdown-Dokument bleibt einfacher Text. Zeichen wie Nummernzeichen, Sternchen und Klammern zeigen einer App, wie Teile dieses Texts dargestellt werden sollen.

Ein Nummernzeichen mit anschliessendem Leerzeichen erzeugt zum Beispiel eine Überschrift. Ein Bindestrich mit Leerzeichen erzeugt einen Listeneintrag.

Mit «Einfügen» ergänzt du Markdown-Elemente. Befehl+4 öffnet die Markdown-Referenz mit Beispielen.

## Mit Überschriften gliedern

Überschriften teilen ein Dokument in sinnvolle Abschnitte. Mit der Gliederung und der Überschriftennavigation eines Screenreaders erleichtern sie auch die Navigation in längeren Dokumenten.

Verwende ein Nummernzeichen für die Hauptüberschrift:

# Hauptüberschrift

Verwende zwei Nummernzeichen für die Überschrift eines Abschnitts:

## Abschnittsüberschrift

Ergänze weitere Nummernzeichen für die Überschriften von Unterabschnitten. Markdown unterstützt sechs Überschriftenebenen.

Verwende die Ebenen möglichst in ihrer Reihenfolge, statt sie nach ihrer sichtbaren Grösse auszuwählen.

## Listen erstellen

Verwende Bindestriche oder Sternchen für eine Aufzählung:

- Erste Idee
- Zweite Idee
- Dritte Idee

Verwende Zahlen für eine Reihenfolge:

1. Das Dokument entwerfen
2. Den Text prüfen
3. Die fertige Datei teilen

Wenn automatische Listen aktiviert sind, setzt die Eingabetaste die aktuelle Liste fort. Drücke sie auf einem leeren Listeneintrag, um die Liste zu beenden.

Du kannst auch eine Aufgabenliste erstellen:

- [x] Die Grundlagen kennenlernen
- [ ] Etwas Interessantes schreiben
- [ ] Das fertige Dokument rendern

## Text hervorheben

Setze einzelne Sternchen um Text, um ihn hervorzuheben:

*Dieser Text erscheint beim Rendern kursiv.*

Verwende zwei Sternchen für eine stärkere Hervorhebung:

**Dieser Text erscheint beim Rendern fett.**

Mit zwei Tilden auf jeder Seite kennzeichnest du etwas als entfernt oder nicht mehr gültig:

~~Dieser Plan hat sich geändert.~~

Verwende Hervorhebungen, wenn sie Bedeutung vermitteln. Ein klarer Satz ist meist hilfreicher, als jedes wichtige Wort zu verzieren.

## Links und Bilder erstellen

Setze den sichtbaren Linktext in eckige Klammern und die Adresse in runde Klammern:

[Die ghostWriter-Website besuchen](https://marconius.com/fun/ghostWriter/)

Ein Bild verwendet eine ähnliche Syntax mit einem Ausrufezeichen am Anfang:

`![Eine hilfreiche Beschreibung des Bildes](https://example.com/image.jpg)`

Die Beschreibung in den eckigen Klammern ist der Alternativtext. Beschreibe das Wesentliche des Bildes, damit Menschen, die es nicht sehen können, dieselben hilfreichen Informationen erhalten.

Um eine angehängte SVG-, PNG- oder JPG-Datei als taktile Grafik zu kennzeichnen, füge den genauen Titel tactile hinzu: `![Taktiler Plan](map.svg "tactile")`

Eine Bildadresse kann auf eine angehängte Datei oder eine Datei im Web verweisen. Beim Rendern eines externen Bildes kann der Server kontaktiert werden, auf dem es liegt.

## Jemanden zitieren

Beginne eine Zeile mit einem Grösser-als-Zeichen, um ein Blockzitat zu erstellen:

> Gutes Schreiben beginnt mit etwas, das es wert ist, gesagt zu werden.

Zitate können mehrere Zeilen und weitere Markdown-Elemente enthalten.

## Gedanken trennen

Drei Bindestriche auf einer eigenen Zeile erzeugen eine horizontale Linie:

---

Eine horizontale Linie kennzeichnet einen Themenwechsel oder eine sinnvolle Trennung zwischen Abschnitten.

## Code oder wörtlichen Text zeigen

Setze einen Gravis vor und hinter ein kurzes Stück Code oder wörtlich zu behandelnden Text, etwa `Befehlstaste-S`.

Verwende drei Gravis vor und nach einem längeren Codebeispiel:

```swift
let appName = "ghostWriter Markdown"
print(appName)
```

Nach den öffnenden Gravis kannst du optional eine Programmiersprache angeben.

## Eine Tabelle erstellen

Verwende senkrechte Striche zwischen Zellen und eine Zeile mit Bindestrichen unter den Spaltenüberschriften:

| Funktion | Wirkung |
| --- | --- |
| Einfügen | Ergänzt Markdown-Elemente |
| Gliederung | Listet Dokumentüberschriften auf |
| Rendern | Zeigt die formatierte Ausgabe |
| Exportieren | Erstellt eine Kopie in einem anderen Format |

Aussagekräftige Spaltenüberschriften helfen allen, eine Tabelle zu verstehen, auch bei der Navigation mit einem Screenreader.

«Einfügen» kann diese Struktur für dich anlegen. Wähle Spalten- und Zeilenanzahl und ersetze dann die erzeugten Spaltennamen und leeren Zellen durch eigene Inhalte.

## Den Editor verwenden

Drücke Befehl+R, um den formatierten Text zu lesen. Mit Befehl+Umschalt+R kehrst du zum Editor zurück.

Mit Befehl+Umschalt+O öffnest du die Dokumentgliederung. Im Editor springst du mit Befehl+Wahl+Abwärtspfeil zur nächsten und mit Befehl+Wahl+Aufwärtspfeil zur vorherigen Überschrift.

Mit Befehl+Wahl+R kannst du schreiben und das formatierte Ergebnis daneben lesen.

## Sichern und teilen

Mit Befehl+1 öffnest du die Mediathek. Öffne über das Menü Ablage eine Markdown-Datei in ihrem ursprünglichen Ordner. Mit Befehl+Wahl+S sicherst du eine Kopie in der Mediathek.

Mit Befehl+E exportierst du eine Kopie. Wähle Braille Ready Format für feste Zeilen und Seiten oder eBraille für ein Buch mit Navigation nach Überschriften.
