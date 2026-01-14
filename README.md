# K8s Pod Forward & Logs

Script de utilidad para trabajar con pods de Kubernetes de forma interactiva.

## Descripcion

`pod-forward-logs.sh` permite:

1. Listar todos los pods de un namespace (con filtro opcional)
2. Seleccionar un pod de forma interactiva
3. Establecer port-forward al pod seleccionado (opcional)
4. Mostrar logs en tiempo real con formato y colores

El script ejecuta el port-forward en segundo plano mientras muestra los logs en primer plano. Al presionar `Ctrl+C`, se limpia automaticamente el proceso de port-forward.

## Requisitos

- `kubectl` instalado y configurado
- Acceso al cluster de Kubernetes
- `jq` para logs resumidos: `brew install jq`
- `pino-pretty` para logs completos: `npm install -g pino-pretty`

## Uso

```bash
./pod-forward-logs.sh [-n namespace] [-p pod_filter] [-r] [-l] [-h]
```

### Opciones

| Opcion | Descripcion | Default |
|--------|-------------|---------|
| `-n` | Namespace de Kubernetes | `default` |
| `-p` | Filtro de busqueda para el nombre del pod | (ninguno) |
| `-r` | Mostrar log completo con pino-pretty | resumido con jq |
| `-l` | Solo logs, sin port-forward | con port-forward |
| `-h` | Mostrar ayuda | - |

### Parametros interactivos

| Parametro | Default | Descripcion |
|-----------|---------|-------------|
| Puerto local | 4040 | Puerto en localhost para acceder al pod |

> El puerto del contenedor (target) es siempre `4040`.

## Formato de logs

### Modo resumido (default)

Muestra los campos principales con colores segun el nivel:

```
[timestamp] level: mensaje METHOD /url
[timestamp] level: mensaje | ERR: method url [code:status]
```

#### Colores por nivel (Pino)

| Nivel | Numerico | Color |
|-------|----------|-------|
| fatal | 60 | rojo |
| error | 50 | rojo |
| warn | 40 | amarillo |
| info | 30 | verde |
| debug | 20 | cyan |
| trace | 10 | cyan |

#### Campos mostrados

- `time`: timestamp del log
- `level`: nivel del log
- `msg`: mensaje
- `req.method`, `req.url`: info del request
- `err.config.method`, `err.config.url`, `err.code`, `err.status`: info de errores

### Modo completo (-r)

Usa `pino-pretty` para mostrar el log JSON completo formateado.

## Ejemplos

```bash
# Namespace default, todos los pods
./pod-forward-logs.sh

# Namespace especifico
./pod-forward-logs.sh -n production

# Filtrar pods por nombre
./pod-forward-logs.sh -n my-namespace -p api

# Solo logs (sin port-forward)
./pod-forward-logs.sh -n my-namespace -p worker -l

# Logs completos con pino-pretty
./pod-forward-logs.sh -n my-namespace -p api -r
```
