from typing import Literal
from uuid import UUID
import re

from pydantic import BaseModel, ConfigDict, Field, AwareDatetime, field_validator, model_validator


class Payload(BaseModel):
    model_config = ConfigDict(extra="forbid", allow_inf_nan=False)


class Login(Payload):
    email: str = Field(min_length=3, max_length=254)
    password: str = Field(min_length=8, max_length=128)

    @field_validator("email")
    @classmethod
    def email_valid(cls, value):
        value = value.strip().lower()
        if not re.fullmatch(r"[^\s@]+@[^\s@]+\.[^\s@]+", value):
            raise ValueError("Email không hợp lệ.")
        return value


class Rename(Payload):
    display_name: str = Field(min_length=2, max_length=40)

    @field_validator("display_name")
    @classmethod
    def name_valid(cls, value):
        value = value.strip()
        if len(value) < 2 or any(ord(c) < 32 for c in value):
            raise ValueError("Tên cần từ 2 đến 40 ký tự, không có ký tự điều khiển.")
        return value


class Register(Login, Rename):
    pass


class Settings(Payload):
    sensitivity: float = Field(ge=.5, le=2)
    movement_sensitivity: float = Field(ge=.5, le=2)
    music: float = Field(ge=0, le=1)
    effects: float = Field(ge=0, le=1)
    muted: bool
    swap_hands: bool
    reduced_effects: bool
    in_game_camera: bool = True
    difficulty: Literal["easy", "normal"]
    control_mode: Literal["keyboard", "oneHand", "twoHands"]


class ExpeditionResult(Payload):
    mission: Literal['signal', 'documents', 'supplies']
    collected: int = Field(ge=0, le=3)
    extracted: bool
    posture: Literal['seated', 'active']
    boss_kills: int = Field(ge=0, le=1)
    medkits_used: int = Field(ge=0, le=100)
    dodges: int = Field(ge=0, le=1000)


class Result(Payload):
    id: UUID
    played_at: AwareDatetime
    ended_at: AwareDatetime | None = None
    won: bool
    seconds: float = Field(ge=0, le=86400)
    score: int = Field(ge=0, le=2147483647)
    kills: int = Field(ge=0, le=2147483647)
    cores: int = Field(ge=0, le=2147483647)
    shots: int = Field(ge=0, le=2147483647)
    hits: int = Field(ge=0, le=2147483647)
    health: float = Field(ge=0, le=100)
    difficulty: Literal["easy", "normal"]
    controls: str = Field(min_length=1, max_length=80)
    reason: str = Field(default="", max_length=1000)
    weapon: str = Field(default="", max_length=80)
    ammo: int | None = Field(default=None, ge=0, le=2147483647)
    reserve: int | None = Field(default=None, ge=0, le=2147483647)
    medkits: int | None = Field(default=None, ge=0, le=2147483647)
    expedition: ExpeditionResult | None = None

    @model_validator(mode="after")
    def consistent(self):
        if self.expedition is not None:
            if self.expedition.extracted != self.won or self.won and self.expedition.collected != 3:
                raise ValueError('Kết quả sơ tán không nhất quán.')
        if self.hits > self.shots or not self.controls.strip():
            raise ValueError("Số liệu lượt chơi không hợp lệ.")
        if self.ended_at is not None and self.ended_at < self.played_at:
            raise ValueError("Ngày kết thúc trước ngày bắt đầu.")
        return self


class UserStatusUpdate(Payload):
    is_active: bool


class UserRoleUpdate(Payload):
    role: Literal["user", "admin"]


class PracticeAttempt(Payload):
    id: UUID
    lesson_id: Literal["move", "shoot", "crouch", "prone", "stand", "reload",
                       "weapon", "door", "hide", "heal", "roll"]
    started_at: AwareDatetime
    completed_at: AwareDatetime | None = None

    @model_validator(mode="after")
    def consistent(self):
        if self.completed_at and self.completed_at < self.started_at:
            raise ValueError("Ngày hoàn thành trước ngày bắt đầu.")
        return self
