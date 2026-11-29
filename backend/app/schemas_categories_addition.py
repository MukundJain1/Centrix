# Replace CategoryItemOut / CustomCategoryIn / CustomCategoryUpdateIn in backend/app/schemas.py

class CategoryItemOut(BaseModel):
    id: str | None
    builtin_key: str | None = None
    name: str
    icon_key: str
    color_hex: str
    counts_as_expense: bool
    is_custom: bool
    is_edited: bool = False


class CustomCategoryIn(BaseModel):
    name: str = Field(min_length=1, max_length=32)
    icon_key: str = Field(default="category", max_length=32)
    color_hex: str = Field(default="#22D0B4", max_length=12)
    counts_as_expense: bool = True


class CustomCategoryUpdateIn(BaseModel):
    counts_as_expense: bool | None = None
    name: str | None = Field(default=None, min_length=1, max_length=32)
    icon_key: str | None = Field(default=None, max_length=32)
    color_hex: str | None = Field(default=None, max_length=12)
