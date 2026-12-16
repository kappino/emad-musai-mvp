"""Funzioni e costanti comuni ai router. Centralizza etichette dei musei e piccole normalizzazioni riutilizzate dal backend.

Confini del modulo: i modelli descrivono i dati, le primitive di sicurezza restano centralizzate
e il motore di navigazione non dipende dalla presentazione Flutter.
"""

LANG_LABEL: dict[str, str] = {
    "it": "italiano",
    "en": "English",
    "es": "español",
    "fr": "français",
}

MUSEUM_NAMES: dict[str, str] = {
    "mann": "MANN (Museo Archeologico Nazionale di Napoli)",
    "uffizi": "Galleria degli Uffizi di Firenze",
}


def clean_room_name(room: str) -> str:
    """Rimuove il suffisso tecnico '(Open Data)' dai nomi delle sale."""
    return room.replace(" (Open Data)", "").strip()


def ensure_https(url: str) -> str:
    """Converte eventuali URL http:// in https://."""
    if url.startswith("http://"):
        return "https://" + url[len("http://"):]
    return url
