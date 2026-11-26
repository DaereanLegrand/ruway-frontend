# Script format

```
MUCHO RUIDO Y POCAS NUECES

Velocidad: 0.92

ACTO I

ESCENA 1. EL REGRESO A MESINA

Personajes: Leonata, Hero, Beatriz, Don Pedro, Claudio, Benedicto y Don Juan.

Jardines de la residencia de LEONATA.

1. LEONATA: Hoy es un día de alegría para Mesina.

2. HERO: Me alegra saber que todos están bien.
```

| Line | Meaning |
|---|---|
| First all-caps paragraph | Play title |
| `Velocidad: 0.92` | Script reading speed (0.6–1.6). Optional. |
| `ACTO <roman\|arabic> [title]` | Opens an act. Repeatable. |
| `ESCENA <n>[.:] [title]` | Opens a scene inside the current act. Repeatable. |
| `Personajes: A, B y C.` | Cast list. Optional; derived from speakers when absent. |
| `[N.] NAME: text` | A spoken line. The number is optional. |
| Anything else | A stage direction. |

Everything before the first `ACTO` is front matter (title, speed, epigraph) and
never becomes a phantom act.

## Per-message overrides

Long-press a message in the script to set its expression tags
(`<laugh>`, `<breath>`, `<sigh>`) and, when it needs to differ from the script,
its own speed. The effective speed is:

```
message override  →  cog override  →  script speed
```

then multiplied by the character's own small tempo tilt so a cast does not
sound uniform.
