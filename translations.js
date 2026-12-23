.pragma library

var strings = {
    "Antigravity Monitor":
        { fr: "Moniteur Antigravity", es: "Monitor de Antigravity" },
    "AI Credits":
        { fr: "Crédits IA", es: "Créditos de IA" },
    "5h Rate Window":
        { fr: "Fenêtre de 5 h", es: "Ventana de 5 h" },
    "Weekly Usage":
        { fr: "Utilisation hebdomadaire", es: "Uso semanal" },
    "used":
        { fr: "utilisé", es: "usado" },
    "left":
        { fr: "restant", es: "restante" },
    "remaining":
        { fr: "restants", es: "restantes" },
    "Resets in":
        { fr: "Réinitialisation dans", es: "Restablecimiento en" },
    "Resetting...":
        { fr: "Réinitialisation...", es: "Restableciendo..." },
    "Not started":
        { fr: "Non démarrée", es: "Sin iniciar" },
    "5h":
        { fr: "5 h", es: "5 h" },
    "7d":
        { fr: "7 j", es: "7 d" },
    "Today":
        { fr: "Aujourd'hui", es: "Hoy" },
    "Week":
        { fr: "Semaine", es: "Semana" },
    "Month":
        { fr: "Mois", es: "Mes" },
    "spent":
        { fr: "dépensés", es: "gastados" },
    "credits":
        { fr: "crédits", es: "créditos" },
    "today":
        { fr: "aujourd'hui", es: "hoy" },
    "weekly":
        { fr: "hebdo", es: "semanal" },
    "Daily Credits Spent":
        { fr: "Crédits dépensés par jour", es: "Créditos gastados por día" },
    "Daily Quota Burn":
        { fr: "Consommation quotidienne", es: "Consumo diario de cuota" },
    "Since":
        { fr: "Depuis", es: "Desde" },
    // Pacing
    "over pace":
        { fr: "au-dessus du rythme", es: "por encima del ritmo" },
    "under pace":
        { fr: "en dessous du rythme", es: "por debajo del ritmo" },
    "On pace":
        { fr: "Dans les temps", es: "Al ritmo previsto" },
    "Over quota":
        { fr: "Quota dépassé", es: "Cuota superada" },
    // Auth / status notices
    "Antigravity CLI (agy) not found. Install it to monitor live model quotas.":
        {
            fr: "Antigravity CLI (agy) introuvable. Installez-le pour suivre vos quotas en direct.",
            es: "No se encontró Antigravity CLI (agy). Instálalo para supervisar tus cuotas en tiempo real."
        },
    "Not signed in to Antigravity CLI. Run `agy login` to see live quotas.":
        {
            fr: "Non connecté à Antigravity CLI. Exécutez `agy login` pour voir les quotas.",
            es: "No has iniciado sesión en Antigravity CLI. Ejecuta `agy login` para ver las cuotas."
        },
    "No per-model quota summary available for this account or API key mode.":
        {
            fr: "Aucun résumé de quota par modèle disponible pour ce compte ou en mode clé API.",
            es: "No hay un resumen de cuotas por modelo disponible para esta cuenta o en modo clave API."
        },
    "Could not refresh Antigravity quotas. Showing the last known values.":
        {
            fr: "Impossible d'actualiser les quotas Antigravity. Dernières valeurs connues affichées.",
            es: "No se pudieron actualizar las cuotas de Antigravity. Se muestran los últimos valores conocidos."
        },
    // Settings
    "Monitor your Google Antigravity model quotas, reset countdowns, pacing, AI credits, and daily burn via the `agy` CLI.":
        {
            fr: "Surveillez vos quotas de modèles Google Antigravity, les délais de réinitialisation, le rythme, les crédits IA et votre consommation quotidienne via `agy`.",
            es: "Supervisa tus cuotas de modelos de Google Antigravity, cuentas regresivas de reinicio, ritmo, créditos de IA y consumo diario mediante `agy`."
        },
    "Refresh Interval":
        { fr: "Intervalle de rafraîchissement", es: "Intervalo de actualización" },
    "How often to query `agy usage` (minutes)":
        { fr: "Fréquence d'interrogation de `agy usage` (minutes)", es: "Frecuencia con la que se consulta `agy usage` (minutos)" },
    "Show pacing":
        { fr: "Afficher le rythme", es: "Mostrar el ritmo de consumo" },
    "Show whether usage is ahead of or behind the time window":
        {
            fr: "Indique si l'utilisation est en avance ou en retard sur la fenêtre de temps",
            es: "Indica si el consumo está adelantado o retrasado respecto a la ventana de tiempo"
        },
    "Show remaining quota":
        { fr: "Afficher le quota restant", es: "Mostrar cuota restante" },
    "Display percentage remaining instead of percentage used":
        {
            fr: "Affiche le pourcentage restant au lieu du pourcentage utilisé",
            es: "Muestra el porcentaje restante en lugar del porcentaje usado"
        },
    "Taskbar Quota Group":
        { fr: "Groupe de quota de la barre", es: "Grupo de cuota en la barra" },
    "Leave empty to automatically track the highest-usage 5-hour bucket, or enter a group name match (e.g. Gemini, Claude).":
        {
            fr: "Laissez vide pour suivre automatiquement la fenêtre de 5 h la plus utilisée, ou saisissez un nom de groupe (ex. Gemini, Claude).",
            es: "Déjalo vacío para seguir automáticamente la ventana de 5 h con mayor uso, o escribe el nombre de un grupo (p. ej. Gemini, Claude)."
        },
    "Auto (highest usage)":
        { fr: "Auto (utilisation la plus élevée)", es: "Auto (mayor uso)" },
    "Custom `agy` Binary Path":
        { fr: "Chemin personnalisé de `agy`", es: "Ruta personalizada del binario `agy`" },
    "Optional override if `agy` is not in PATH, ~/.local/bin, or ~/.antigravity/bin.":
        {
            fr: "Remplacement facultatif si `agy` n'est pas dans PATH, ~/.local/bin ou ~/.antigravity/bin.",
            es: "Ruta opcional si `agy` no está en PATH, ~/.local/bin o ~/.antigravity/bin."
        }
};

function tr(key, lang) {
    if (!lang || lang === "en" || !strings[key] || !strings[key][lang])
        return key;
    return strings[key][lang];
}
