#!/bin/bash
# ══════════════════════════════════════════════════════════════════════
#  corrector_examen.sh — Corrector de exámenes con yad
#  Requiere: yad, bc
# ══════════════════════════════════════════════════════════════════════

# ── Verificar dependencias ────────────────────────────────────────────
for cmd in yad bc; do
    command -v "$cmd" &>/dev/null || {
        echo "ERROR: Se requiere '$cmd'. Instálalo con:"
        echo "  apt  :  sudo apt install $cmd"
        echo "  dnf  :  sudo dnf install $cmd"
        echo "  pacman:  sudo pacman -S $cmd"
        exit 1
    }
done

# ══════════════════════════════════════════════════════════════════════
#  1. CONFIGURACIÓN GENERAL DEL EXAMEN
# ══════════════════════════════════════════════════════════════════════
config=$(yad \
    --title="Corrector de Exámenes" \
    --form \
    --width=440 \
    --separator="|" \
    --image="accessories-text-editor" \
    --text="<b><big>📋 Configuración del Examen</big></b>\n" \
    --field="Nombre del examen:"            "Mi Examen" \
    --field="Valor total del examen (pts):NUM" "100!1..9999!1!0" \
    --field="El examen vale (% sobre):NUM"  "100!1..9999!1!0" \
    --field="Número de partes:NUM"          "3!1..20!1!0" \
    --button="gtk-cancel:1" \
    --button="Siguiente ▶:0") || exit 0

nombre=$(       cut -d'|' -f1 <<< "$config")
total_puntos=$( cut -d'|' -f2 <<< "$config")
escala_pct=$(   cut -d'|' -f3 <<< "$config")
num_partes=$(   cut -d'|' -f4 <<< "$config")

# Normalizar: quitar decimales que yad puede agregar
total_puntos=${total_puntos%,*}; total_puntos=${total_puntos%.*}
escala_pct=${escala_pct%,*};     escala_pct=${escala_pct%.*}
num_partes=${num_partes%,*};     num_partes=${num_partes%.*}

# Validar que el nombre no esté vacío
[[ -z "$nombre" ]] && nombre="Examen sin nombre"

# ══════════════════════════════════════════════════════════════════════
#  2. CONFIGURACIÓN DE CADA PARTE
# ══════════════════════════════════════════════════════════════════════
declare -a pnombre pitems pvalor
puntos_asignados="0"   # acumulador para validar contra total_puntos

for (( p=1; p<=num_partes; p++ )); do

    [[ $p -lt $num_partes ]] && btn_label="Siguiente ▶" || btn_label="Continuar ▶"

    # Puntos que aún quedan por asignar al entrar a esta parte
    puntos_restantes=$(echo "scale=2; $total_puntos - $puntos_asignados" | bc)

    # Si es la última parte, el valor máximo posible está fijado
    if [[ $p -eq $num_partes ]]; then
        aviso_restantes="<b><span foreground='#b8860b'>⚠ Esta es la última parte.\nDebe usar exactamente los $puntos_restantes pts restantes.</span></b>\n"
    else
        aviso_restantes="<span foreground='#2e7d32'>✔ Puntos disponibles aún por asignar: <b>$puntos_restantes pts</b></span>\n"
    fi

    # Loop de reintento si el usuario se pasa de los puntos disponibles
    while true; do
        pcfg=$(yad \
            --title="Corrector de Exámenes — Parte $p de $num_partes" \
            --form \
            --width=460 \
            --separator="|" \
            --text="<b>Configuración — Parte $p de $num_partes</b>\n${aviso_restantes}" \
            --field="Nombre de la parte:"         "Parte $p" \
            --field="Número de ítems:NUM"         "5!1..100!1!0" \
            --field="Valor por ítem (puntos):NUM"  "10!0..999!0.5!1" \
            --button="gtk-cancel:1" \
            --button="$btn_label:0") || exit 0

        n=$(cut -d'|' -f2 <<< "$pcfg")
        n=${n%,*}; n=${n%.*}

        v=$(cut -d'|' -f3 <<< "$pcfg")
        v=${v/,/.}   # normalizar separador decimal (coma → punto)

        valor_parte=$(echo "scale=2; $n * $v" | bc)

        # ── Validación 1: esta parte no puede superar los puntos restantes ──
        if (( $(echo "$valor_parte > $puntos_restantes" | bc -l) )); then
            yad --title="Error de puntos" \
                --image="dialog-error" \
                --width=420 \
                --text="<b>La parte $p supera los puntos disponibles.</b>\n\n  Ítems × valor = <b>$n × $v = $valor_parte pts</b>\n  Puntos restantes disponibles: <b>$puntos_restantes pts</b>\n\nReduce el número de ítems o el valor por ítem." \
                --button="gtk-ok:0"
            # Actualizar aviso y volver a pedir esta parte
            aviso_restantes="<b><span foreground='#c62828'>❌ Error previo. Puntos disponibles: $puntos_restantes pts</span></b>\n"
            continue
        fi

        # ── Validación 2: si es la última parte debe usar EXACTAMENTE lo que queda ──
        if [[ $p -eq $num_partes ]] && (( $(echo "$valor_parte != $puntos_restantes" | bc -l) )); then
            yad --title="Error de puntos" \
                --image="dialog-error" \
                --width=440 \
                --text="<b>La última parte debe agotar exactamente los puntos restantes.</b>\n\n  Ítems × valor = <b>$n × $v = $valor_parte pts</b>\n  Puntos que deben quedar en cero: <b>$puntos_restantes pts</b>\n\nAjusta los ítems o el valor para que sumen <b>$puntos_restantes pts</b>." \
                --button="gtk-ok:0"
            aviso_restantes="<b><span foreground='#c62828'>❌ Error previo. Debes asignar exactamente $puntos_restantes pts.</span></b>\n"
            continue
        fi

        # ── Todo correcto: guardar y salir del while ──────────────────────
        break
    done

    pnombre[$p]=$(cut -d'|' -f1 <<< "$pcfg")
    [[ -z "${pnombre[$p]}" ]] && pnombre[$p]="Parte $p"
    pitems[$p]=$n
    pvalor[$p]=$v

    puntos_asignados=$(echo "scale=2; $puntos_asignados + $valor_parte" | bc)
done

num_estudiante=0

# ══════════════════════════════════════════════════════════════════════
#  LOOP PRINCIPAL — se repite por cada estudiante
# ══════════════════════════════════════════════════════════════════════
while true; do

    (( num_estudiante++ ))

    # ── Pedir nombre del estudiante ───────────────────────────────────
    estudiante=$(yad \
        --title="Estudiante $num_estudiante" \
        --form \
        --width=400 \
        --separator="|" \
        --text="<b>Estudiante #$num_estudiante</b>\n" \
        --field="Nombre del estudiante:" "" \
        --button="gtk-cancel:1" \
        --button="Iniciar corrección ▶:0") || exit 0

    estudiante=$(cut -d'|' -f1 <<< "$estudiante")
    [[ -z "$estudiante" ]] && estudiante="Estudiante $num_estudiante"

    # ══════════════════════════════════════════════════════════════════
    #  3. CORRECCIÓN ÍTEM POR ÍTEM (checkbox por parte)
    # ══════════════════════════════════════════════════════════════════
    total_obtenido="0"
    reporte_texto=""

    for (( p=1; p<=num_partes; p++ )); do

        n="${pitems[$p]}"
        v="${pvalor[$p]}"
        nombre_parte="${pnombre[$p]}"

        [[ $p -lt $num_partes ]] && btn_label="Siguiente ▶" || btn_label="Ver Resultado ▶"

        # Construir filas: todos marcados como correctos por defecto
        rows=()
        for (( i=1; i<=n; i++ )); do
            rows+=("TRUE" "Ítem $i")
        done

        result=$(yad \
            --title="Corrección — ${nombre_parte}  ·  $estudiante" \
            --list \
            --width=400 --height=480 \
            --separator="|" \
            --text="<b>${nombre_parte}</b>   ·   Valor por ítem: <b>${v} pts</b>\n<small>Desmarca los ítems <u>incorrectos</u></small>\n" \
            --column="✔:CHK" \
            --column="Ítem" \
            --print-all \
            --button="gtk-cancel:1" \
            --button="${btn_label}:0" \
            "${rows[@]}") || exit 0

        # Contar ítems correctos (checkboxes TRUE)
        correctos=0
        while IFS='|' read -r chk _item; do
            [[ "$chk" == "TRUE" ]] && (( correctos++ ))
        done <<< "$result"

        incorrectos=$(( n - correctos ))
        puntos_parte=$(echo "scale=2; $correctos * $v" | bc)
        max_parte=$(   echo "scale=2; $n * $v"          | bc)
        total_obtenido=$(echo "scale=2; $total_obtenido + $puntos_parte" | bc)

        reporte_texto+="  <b>${nombre_parte}</b>\n"
        reporte_texto+="  Correctos: $correctos  |  Incorrectos: $incorrectos  |  Total ítems: $n\n"
        reporte_texto+="  Puntos: <b>$puntos_parte</b> / $max_parte pts\n\n"
    done

    # ══════════════════════════════════════════════════════════════════
    #  4. RESULTADO FINAL
    # ══════════════════════════════════════════════════════════════════
    porcentaje=$(echo "scale=2; $total_obtenido * $escala_pct / $total_puntos" | bc)
    pct_norm=$(  echo "scale=2; $total_obtenido * 100   / $total_puntos" | bc)

    # Etiqueta de calificación (siempre sobre base 100 para comparar)
    if   (( $(echo "$pct_norm >= 90" | bc -l) )); then estado="⭐ Excelente"
    elif (( $(echo "$pct_norm >= 75" | bc -l) )); then estado="✅ Aprobado"
    elif (( $(echo "$pct_norm >= 60" | bc -l) )); then estado="⚠️  Aprobado mínimo"
    else                                                estado="❌ No aprobado"
    fi

    divisor="━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

    yad \
        --title="Resultado — $estudiante" \
        --width=500 \
        --image="accessories-calculator" \
        --text="\
<b><big>📋 $nombre</big></b>
<b>👤 $estudiante</b>
$divisor

<b>Desglose por partes:</b>

${reporte_texto}$divisor

🎯 Puntos obtenidos:   <b><big>$total_obtenido / $total_puntos pts</big></b>
📊 Porcentaje:         <b><big>$porcentaje / $escala_pct</big></b>

<b><big>$estado</big></b>" \
        --button="Salir:1" \
        --button="👤 Nuevo estudiante:0"

    # Botón 0 = Nuevo estudiante → continuar loop
    # Botón 1 o cerrar ventana  → salir
    [[ $? -eq 0 ]] || break

done

exit 0
