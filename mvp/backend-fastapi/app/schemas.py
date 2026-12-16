"""Contratti dati dell'API. Definisce modelli Pydantic per richieste e risposte, vincoli di validazione e strutture condivise tra client e backend.

Confini del modulo: i modelli descrivono i dati, le primitive di sicurezza restano centralizzate
e il motore di navigazione non dipende dalla presentazione Flutter.
"""

from typing import Literal

from pydantic import BaseModel, ConfigDict, EmailStr, Field

ArtworkStatus = Literal["exhibited", "on_loan", "restoration"]
GuideTone = Literal["standard", "kids", "expert"]
GuideLanguage = Literal["it", "en", "es", "fr"]
LlmProviderName = Literal["groq", "gemini", "local"]
TourCategory = Literal["Collezione", "Piano", "Tema"]

# Coordinate di default usate dai seed Open Data per opere non ancora posizionate in planimetria.
UNMAPPED_COORDS: tuple[float, float] = (0.5, 0.5)


class LoginRequest(BaseModel):
    email: EmailStr
    password: str = Field(..., min_length=1, max_length=128)


class CuratorOut(BaseModel):
    id: int
    name: str
    email: str
    museum_id: str = "mann"
    created_at: str


class LoginResponse(BaseModel):
    token: str
    curator: CuratorOut


class ArtworkOut(BaseModel):
    id: int
    museum_id: str = "mann"
    code: str
    title: str
    artist: str
    period: str
    floor: int
    floor_label: str
    room: str
    room_order: int
    map_x: float
    map_y: float
    status: ArtworkStatus
    status_note: str
    summary: str
    description: str
    image_url: str
    updated_at: str

    @property
    def has_mapped_location(self) -> bool:
        return (self.map_x, self.map_y) != UNMAPPED_COORDS


class ArtworkUpsertRequest(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)

    museum_id: str = Field("mann", min_length=2, max_length=40)
    code: str = Field(..., min_length=2, max_length=40)
    title: str = Field(..., min_length=2, max_length=160)
    artist: str = Field(..., min_length=2, max_length=160)
    period: str = Field(..., min_length=2, max_length=120)
    floor: int = Field(0, ge=-2, le=5)
    floor_label: str = Field("Piano Terra", min_length=2, max_length=60)
    room: str = Field(..., min_length=2, max_length=120)
    room_order: int = Field(1, ge=1, le=999)
    map_x: float = Field(0.5, ge=0.0, le=1.0)
    map_y: float = Field(0.5, ge=0.0, le=1.0)
    status: ArtworkStatus = "exhibited"
    status_note: str = Field("", max_length=300)
    summary: str = Field(..., min_length=10, max_length=600)
    description: str = Field(..., min_length=20, max_length=5000)
    image_url: str = Field("", max_length=600)


class ArtworkAvailabilityRequest(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)

    status: ArtworkStatus
    status_note: str = Field("", max_length=300)


class RouteRequest(BaseModel):
    artwork_ids: list[int] = Field(..., min_length=1, max_length=30)
    accessible: bool = False
    start_room: str | None = None
    preserve_order: bool = False


class RouteStopOut(BaseModel):
    step: int
    artwork: ArtworkOut
    available: bool
    warning: str = ""
    path_from_prev: list[str] = Field(default_factory=list)


class RouteResponse(BaseModel):
    total_selected: int
    available_count: int
    unavailable_count: int
    estimated_minutes: int
    stops: list[RouteStopOut]


class TourContext(BaseModel):
    title: str = Field("", max_length=160)
    stop_ids: list[int] = Field(..., min_length=1, max_length=200)


class ChatTurn(BaseModel):
    question: str = Field(..., max_length=600)
    answer: str = Field(..., max_length=6000)


class AskRequest(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)

    question: str = Field(..., min_length=2, max_length=600)
    language: GuideLanguage = "it"
    tone: GuideTone = "standard"
    provider: LlmProviderName | None = None
    model: str | None = None
    tour: TourContext | None = None
    history: list[ChatTurn] = Field(default_factory=list, max_length=6)


class AskResponse(BaseModel):
    question_id: int
    artwork_id: int
    question: str
    answer: str
    language: str
    tone: str
    llm_provider: str
    llm_model: str
    latency_ms: int


class NarrateStopRequest(BaseModel):
    language: Literal["it", "en", "es", "fr"] = "it"
    tone: Literal["standard", "kids", "expert"] = "standard"
    next_artwork_id: int | None = None
    step_index: int | None = Field(default=None, ge=1)
    total_steps: int | None = Field(default=None, ge=1)
    tour_title: str | None = Field(default=None, max_length=120)
    provider: str | None = None
    model: str | None = None
    accessible: bool = False


class NarrateStopResponse(BaseModel):
    artwork_id: int
    narration: str
    next_artwork_id: int | None = None
    next_artwork_title: str | None = None
    next_room: str | None = None
    floor_change: bool = False
    language: str
    tone: str
    llm_provider: str
    llm_model: str
    latency_ms: int


class CuratorDraftRequest(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)

    title: str = Field(..., min_length=2, max_length=160)
    artist: str = Field("", max_length=160)
    period: str = Field("", max_length=120)
    raw_notes: str = Field("", max_length=4000)
    provider: LlmProviderName | None = None
    model: str | None = None


class CuratorDraftResponse(BaseModel):
    summary: str
    description: str
    llm_provider: str
    llm_model: str
    latency_ms: int


class VisitorQuestionOut(BaseModel):
    id: int
    artwork_id: int
    question: str
    answer: str
    language: str
    tone: str
    llm_provider: str
    llm_model: str
    latency_ms: int
    is_gap: bool = False
    created_at: str


class ArtworkDoubtSummaryOut(BaseModel):
    artwork_id: int
    artwork_title: str
    room: str
    status: ArtworkStatus
    questions_count: int
    gaps_count: int = 0
    recent_questions: list[VisitorQuestionOut]


class ReportArtworkStat(BaseModel):
    artwork_id: int
    title: str
    room: str
    questions_count: int
    gaps_count: int


class ReportGapItem(BaseModel):
    artwork_id: int
    artwork_title: str
    room: str
    question: str
    language: str
    created_at: str


class CuratorReportOut(BaseModel):
    museum_id: str
    generated_at: str
    total_artworks: int
    exhibited_artworks: int
    unavailable_artworks: int
    enriched_artworks: int
    total_questions: int
    total_gaps: int
    gap_rate_pct: float
    unasked_exhibited_artworks: int
    languages_breakdown: dict[str, int]
    tones_breakdown: dict[str, int]
    top_artworks: list[ReportArtworkStat]
    top_gaps: list[ReportGapItem]


class CustomTourPlanRequest(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)

    museum_id: str = Field(default="mann", min_length=2, max_length=40)
    request_text: str = Field(..., min_length=4, max_length=500)
    language: GuideLanguage = "it"
    provider: LlmProviderName | None = None
    model: str | None = None
    accessible: bool = False


class CustomTourPlanResponse(BaseModel):
    museum_id: str
    title: str
    tone: GuideTone = "standard"
    estimated_minutes: int
    rationale: str
    artwork_ids: list[int]
    llm_provider: str
    llm_model: str
    latency_ms: int


class DoubtsAiSynthesisOut(BaseModel):
    artwork_id: int
    questions_analyzed: int
    synthesis: str
    llm_provider: str
    llm_model: str
    latency_ms: int


class TourCreateIn(BaseModel):
    museum_id: str = Field(default="mann", min_length=2, max_length=40)
    title: str = Field(..., min_length=2, max_length=120)
    category: TourCategory = "Collezione"
    description: str = Field(default="", max_length=400)
    estimated_minutes: int = Field(default=25, ge=5, le=240)
    artwork_ids: list[int] = Field(..., min_length=1, max_length=60)


class TourOut(BaseModel):
    id: int
    museum_id: str = "mann"
    title: str
    category: str
    description: str
    estimated_minutes: int
    artwork_ids: list[int]
    created_at: str


class AssistantChatIn(BaseModel):
    museum_id: str = Field(default="mann", min_length=2, max_length=40)
    message: str = Field(..., min_length=2, max_length=600)
    language: GuideLanguage = "it"
    provider: LlmProviderName | None = None
    model: str | None = None


class SuggestedArtworkOut(BaseModel):
    id: int
    title: str
    room: str
    floor_label: str
    status: str


class AssistantChatOut(BaseModel):
    reply: str
    suggested_artworks: list[SuggestedArtworkOut]
    llm_provider: str
    llm_model: str
    latency_ms: int


class OpenDataPreviewRequest(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)

    qid: str = Field("", max_length=32)
    limit: int = Field(1000, ge=5, le=5000)


class OpenDataCandidateOut(BaseModel):
    qid: str
    title: str
    artist: str
    period: str
    description: str
    image_url: str
    already_imported: bool = False


class OpenDataPreviewResponse(BaseModel):
    qid: str
    source: str
    candidates: list[OpenDataCandidateOut]


class OpenDataImportItem(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)

    qid: str = Field(..., min_length=2, max_length=32)
    title: str = Field(..., min_length=2, max_length=160)
    artist: str = Field("", max_length=160)
    period: str = Field("", max_length=120)
    description: str = Field("", max_length=2000)
    image_url: str = Field("", max_length=500)


class OpenDataImportRequest(BaseModel):
    items: list[OpenDataImportItem] = Field(..., min_length=1, max_length=60)


class OpenDataImportResponse(BaseModel):
    imported_count: int
    skipped_count: int


class TourAiDraftRequest(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)

    prompt: str = Field(..., min_length=3, max_length=400)


class TourAiDraftResponse(BaseModel):
    title: str
    description: str
    artwork_ids: list[int]
    llm_provider: str
    llm_model: str
    latency_ms: int


MapNodeType = Literal["room", "entrance", "stairs", "elevator"]


class MapNodeCreateRequest(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)

    floor: int = Field(0, ge=-2, le=5)
    node_key: str = Field("", max_length=64)
    label: str = Field(..., min_length=1, max_length=120)
    node_type: MapNodeType = "room"
    x: float = Field(..., ge=0.0, le=1.0)
    y: float = Field(..., ge=0.0, le=1.0)
    radius: float = Field(0.05, ge=0.01, le=0.35)


class MapNodeOut(BaseModel):
    id: int
    museum_id: str
    floor: int
    node_key: str
    label: str
    node_type: MapNodeType
    x: float
    y: float
    radius: float


class MapEdgeCreateRequest(BaseModel):
    from_node_id: int = Field(..., ge=1)
    to_node_id: int = Field(..., ge=1)
    weight: float = Field(10.0, gt=0.0, le=600.0)
    requires_stairs: bool = False


class MapEdgeOut(BaseModel):
    id: int
    museum_id: str
    from_node_id: int
    to_node_id: int
    weight: float
    requires_stairs: bool


class MapGraphOut(BaseModel):
    museum_id: str
    nodes: list[MapNodeOut]
    edges: list[MapEdgeOut]
