# Dynamic Island

Isla dinámica (o notch) para Quickshell en Hyprland: música con letras, cronómetro, portapapeles, avisos, capturas, grabación, monitor del sistema y asistente con Groq.

## Instalación (Arch / CachyOS)

1. Instala las dependencias:

```
sudo pacman -S --needed git quickshell curl cliphist wl-clipboard grim slurp wf-recorder libnotify libpulse xdg-user-dirs iputils
```

2. Descarga la isla:

```
git clone https://github.com/Crowbarjones7/dynamic-island.git ~/.config/quickshell/dynamic-island
```

3. Ejecútala:

```
qs -c dynamic-island -d
```

## Inicio automático

Añade a la configuración de Hyprland (`hyprland.conf`):

```
exec-once = qs -c dynamic-island -d
exec-once = wl-paste --watch cliphist store
```

La segunda línea guarda el historial del portapapeles.

## Asistente Groq (opcional)

Crea una clave en https://console.groq.com y guárdala en `~/.config/isla-groq.key`. No la compartas ni la subas a GitHub.

## Actualizar

```
git -C ~/.config/quickshell/dynamic-island pull
```

## Nota

La temperatura de la CPU solo se muestra en procesadores AMD (k10temp).
