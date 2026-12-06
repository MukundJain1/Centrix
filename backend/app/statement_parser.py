import csv
import io
import re
from collections.abc import Sequence
from dataclasses import dataclass
from datetime import date, datetime
from decimal import Decimal, InvalidOperation

import time
import openpyxl
from pypdf import PdfReader
from pypdf.errors import DependencyError

from .errors import ApiError
import logging

from collections.abc import Callable

logger = logging.getLogger(__name__)
MAX_PDF_PAGES = 300
PDF_TIME_BUDGET_SECONDS = 40.0
ProgressCallback = Callable[[int, int, str], None]  # (done, total, label)

@dataclass
class ParsedStatementRow:
    occurred_date: date
    amount: Decimal
    merchant: str
    payee_vpa: str | None
    utr_ref: str | None
    tx_type: str  # 'expense' | 'income' | 'moved'
    raw_narration: str


_DATE_FORMATS = (
    "%d/%m/%Y",
    "%d-%m-%Y",
    "%d.%m.%Y",
    "%d/%m/%y",
    "%d-%m-%y",
    "%d.%m.%y",
    "%d %b %Y",
    "%d-%b-%Y",
    "%d %b, %Y",
    "%d %b %y",
    "%d-%b-%y",
    "%d %B %Y",
    "%d %B, %Y",
    "%Y-%m-%d",
    "%Y/%m/%d",
)

_LEADING_DATE_RE = re.compile(
    r"^\s*(?:\d{1,4}[\s|.-]+)?(\d{1,2}[./-]\d{1,2}[./-]\d{2,4}|\d{1,2}[\s-][A-Za-z]{3,9},?[\s-]\d{2,4}|\d{4}[./-]\d{1,2}[./-]\d{1,2})\b"
)

_AMOUNT_TOKEN_RE = re.compile(
    r"(?<!\d)((?:\d{1,3}(?:,\d{2,3})+|\d+)\.\d{1,2})(?:\s*\(?(dr|cr)\)?)?(?!\d)",
    re.IGNORECASE,
)

_UTR_RE = re.compile(r"\b(\d{12})\b")
_VPA_RE = re.compile(r"([a-zA-Z0-9._-]+@[a-zA-Z0-9]+)")
_PAREN_NAME_RE = re.compile(r"[a-zA-Z0-9._-]+@[a-zA-Z0-9]+\s*\(([^()]{2,50})\)")

_CREDIT_MARKERS = (
    "upi/cr",
    "upi-cr",
    "neft cr",
    "imps cr",
    "rtgs cr",
    "by transfer",
    "credited",
    "salary",
    "refund",
    "cashback",
    "reversal",
    "rev-",
    "int.pd",
    "interest paid",
    "dividend",
)

_ATM_OR_SELF_MARKERS = (
    "atm ",
    "atm-",
    "atm/",
    "atm wdl",
    "cash withdrawal",
    "self transfer",
    "own account",
    "own a/c",
)

_NOISE_TOKENS = {
    "upi", "dr", "cr", "imps", "neft", "rtgs", "pos", "ecom", "inb", "mb",
    "ach", "nach", "p2a", "p2m", "pay", "payment", "transfer", "trf",
    "to", "by", "from", "txn", "ref", "utr", "vpa", "info", "alert",
    "credit", "debit", "credited", "debited", "bank", "a", "c", "ac",
    "hdfc", "icici", "sbi", "sbin", "axis", "utib", "kotak", "kkbk",
    "idfc", "yesb", "okicici", "okhdfcbank", "oksbi", "okaxis",
    "ybl", "ibl", "axl", "paytm", "pthdfc", "ptsbi", "ptaxis", "ptyes",
}


def parse_date_value(raw: object) -> date | None:
    if isinstance(raw, datetime):
        return raw.date()
    if isinstance(raw, date):
        return raw
    if raw is None:
        return None
    text = str(raw).strip()
    if not text:
        return None
    date_part = text.split()[0] if len(text.split()[0]) >= 6 else text
    for candidate in (date_part, text):
        cleaned = re.sub(r"\s+", " ", candidate.strip()).title()
        for fmt in _DATE_FORMATS:
            try:
                parsed = datetime.strptime(cleaned, fmt).date()
                if 2000 <= parsed.year <= 2100:
                    return parsed
            except ValueError:
                continue
    return None


def parse_decimal_amount(raw: object) -> Decimal | None:
    if raw is None:
        return None
    if isinstance(raw, Decimal):
        return raw if raw > 0 else None
    if isinstance(raw, (int, float)):
        if raw <= 0:
            return None
        return Decimal(str(round(float(raw), 2)))

    text = str(raw).strip()
    if not text or text in {"-", "--", "0", "0.0", "0.00", "nil", "null"}:
        return None
    cleaned = re.sub(r"(?i)(?:₹|rs\.?|inr|\bdr\b|\bcr\b|\(|\)|\s|,)", "", text)
    if not cleaned:
        return None
    try:
        val = Decimal(cleaned)
        if val <= 0 or val > Decimal("10000000"):
            return None
        return val.quantize(Decimal("0.01"))
    except InvalidOperation:
        return None


def _vpa_to_clean_name(vpa: str | None) -> str:
    if not vpa or "@" not in vpa:
        return ""
    handle = vpa.split("@", 1)[0].lower()
    handle = re.sub(
        r"\.(?:payu|rzp|razorpay|cashfree|bharatpe|paytm|ybl|oksbi|okicici|okaxis|okhdfcbank)$",
        "",
        handle,
    )
    handle = re.sub(r"[._-]+", " ", handle)
    handle = re.sub(r"\d+$", "", handle).strip()
    words = [w for w in handle.split() if w not in _NOISE_TOKENS]
    return " ".join(words).title()


def extract_narration_details(narration: str) -> tuple[str, str | None, str | None]:
    raw = re.sub(r"\s+", " ", narration).strip()
    raw = re.sub(
        r"(?i)^(?:credit|debit)\s+alert[!:\s-]*(?:₹|rs\.?|inr)?\s*[0-9,.]+\s*(?:credited|debited)\s*(?:to|from)?\s*(?:hdfc|icici|sbi|axis|kotak|idfc|yes)?\s*bank\s*a/?c\s*[x*\d]+\s*(?:on\s+\d{1,2}[-/]\d{1,2}[-/]\d{2,4})?\s*(?:from|by|to)?\s*(?:vpa\s+)?",
        "",
        raw,
    ).strip()

    vpa_match = _VPA_RE.search(raw)
    vpa = vpa_match.group(1).lower() if vpa_match else None

    utr_match = _UTR_RE.search(raw)
    utr = utr_match.group(1) if utr_match else None

    lower = raw.lower()
    if lower.startswith("atm ") or "atm wdl" in lower or "cash withdrawal" in lower:
        return "ATM Cash Withdrawal", vpa, utr

    # Check parenthesized real name right after VPA: "mom@oksbi (SUNITA JAIN)"
    paren_match = _PAREN_NAME_RE.search(raw)
    if paren_match:
        p_name = re.sub(r"\s+", " ", paren_match.group(1)).strip(" .,-_")
        p_words = [
            w for w in p_name.split()
            if w.lower() not in _NOISE_TOKENS and not re.fullmatch(r"\d+", w)
        ]
        if len(" ".join(p_words)) >= 2:
            cleaned_p = " ".join(p_words)
            return (cleaned_p.title() if cleaned_p.isupper() else cleaned_p)[:80], vpa, utr

    parts = re.split(r"[/|-]+", raw)
    candidates: list[str] = []

    for part in parts:
        token = part.strip()
        if not token:
            continue
        if "@" in token:
            vpa_cand = _vpa_to_clean_name(token)
            if len(vpa_cand) >= 2:
                candidates.append(vpa_cand)
            continue

        token = re.sub(r"(?i)^pos\s+\d{4}[x*]+\d{4}\s*", "", token).strip()
        token = re.sub(r"(?i)^ecom\s+\d{4}[x*]+\d{4}\s*", "", token).strip()
        token = token.split("(")[0].strip()

        if re.fullmatch(r"[\d.,:-]+", token):
            continue
        if re.fullmatch(r"[A-Za-z]{4}0[A-Za-z0-9]{6}", token):
            continue

        words = [
            w
            for w in re.split(r"\s+", token)
            if w.lower().strip(".,-_") not in _NOISE_TOKENS
            and not re.fullmatch(r"\d+", w)
        ]
        cleaned = " ".join(words).strip(" .,-_")
        if len(cleaned) >= 2:
            candidates.append(cleaned)

    best = ""
    for cand in candidates:
        alpha_count = sum(1 for ch in cand if ch.isalpha())
        if alpha_count >= 2:
            best = cand
            break

    if not best and vpa:
        best = _vpa_to_clean_name(vpa)

    if not best:
        best = re.sub(r"[^a-zA-Z0-9 &._'-]", " ", raw)
        best = re.sub(r"\s+", " ", best).strip()

    if best.isupper():
        best = best.title()

    return (best[:80] or "Bank Entry"), vpa, utr


def _parse_tabular_rows(rows: Sequence[Sequence[object]]) -> list[ParsedStatementRow]:
    if not rows:
        return []

    header_idx = -1
    col_date = -1
    col_desc = -1
    col_debit = -1
    col_credit = -1
    col_amount = -1
    col_type = -1

    for idx, row in enumerate(rows[:30]):
        cells = [str(c or "").strip().lower() for c in row]
        if not any(cells):
            continue

        d_i = next(
            (
                i
                for i, c in enumerate(cells)
                if any(k in c for k in ("txn date", "transaction date", "trans date", "value date", "date"))
            ),
            -1,
        )
        desc_i = next(
            (
                i
                for i, c in enumerate(cells)
                if any(k in c for k in ("narration", "description", "particulars", "remarks", "details", "merchant"))
            ),
            -1,
        )
        dr_i = next(
            (
                i
                for i, c in enumerate(cells)
                if any(k in c for k in ("debit", "withdrawal", "dr amt", "paid out")) or c == "dr"
            ),
            -1,
        )
        cr_i = next(
            (
                i
                for i, c in enumerate(cells)
                if any(k in c for k in ("credit", "deposit", "cr amt", "paid in")) or c == "cr"
            ),
            -1,
        )
        amt_i = next(
            (
                i
                for i, c in enumerate(cells)
                if any(k in c for k in ("amount", "amt")) and "bal" not in c
            ),
            -1,
        )
        type_i = next(
            (
                i
                for i, c in enumerate(cells)
                if any(k in c for k in ("dr/cr", "cr/dr", "type", "txn type"))
            ),
            -1,
        )

        if d_i >= 0 and (desc_i >= 0 or dr_i >= 0 or cr_i >= 0 or amt_i >= 0):
            header_idx = idx
            col_date = d_i
            col_desc = desc_i
            col_debit = dr_i
            col_credit = cr_i
            col_amount = amt_i
            col_type = type_i
            break

    parsed: list[ParsedStatementRow] = []
    start_row = header_idx + 1 if header_idx >= 0 else 0

    for row in rows[start_row:]:
        if not row:
            continue

        tx_date: date | None = None
        if 0 <= col_date < len(row):
            tx_date = parse_date_value(row[col_date])
        if tx_date is None:
            for cell in row[:3]:
                tx_date = parse_date_value(cell)
                if tx_date is not None:
                    break
        if tx_date is None:
            continue

        narration = ""
        if 0 <= col_desc < len(row) and row[col_desc] is not None:
            narration = str(row[col_desc]).strip()
        if not narration:
            text_cells = [
                str(c).strip()
                for c in row
                if c is not None
                and len(str(c).strip()) >= 4
                and parse_date_value(c) is None
                and parse_decimal_amount(c) is None
            ]
            narration = " ".join(text_cells)
        if not narration:
            continue

        lower_narr = narration.lower()
        tx_amount: Decimal | None = None
        tx_type = "expense"

        if 0 <= col_debit < len(row) or 0 <= col_credit < len(row):
            dr_val = parse_decimal_amount(row[col_debit]) if 0 <= col_debit < len(row) else None
            cr_val = parse_decimal_amount(row[col_credit]) if 0 <= col_credit < len(row) else None
            if dr_val is not None and dr_val > 0:
                tx_amount = dr_val
                tx_type = "expense"
            elif cr_val is not None and cr_val > 0:
                tx_amount = cr_val
                tx_type = "income"
            else:
                continue
        elif 0 <= col_amount < len(row):
            raw_amt_cell = row[col_amount]
            amt_val = parse_decimal_amount(raw_amt_cell)
            if amt_val is None:
                continue
            type_flag = ""
            if 0 <= col_type < len(row) and row[col_type] is not None:
                type_flag = str(row[col_type]).strip().lower()
            raw_amt_str = str(raw_amt_cell or "").strip().lower()

            is_credit = (
                "cr" in type_flag
                or raw_amt_str.endswith("cr")
                or raw_amt_str.startswith("+")
                or any(m in lower_narr for m in _CREDIT_MARKERS)
            )
            tx_amount = amt_val
            tx_type = "income" if is_credit else "expense"

        if tx_amount is None or tx_amount <= 0:
            continue

        if tx_type == "expense" and any(m in lower_narr for m in _ATM_OR_SELF_MARKERS):
            tx_type = "moved"

        merchant, vpa, utr = extract_narration_details(narration)
        parsed.append(
            ParsedStatementRow(
                occurred_date=tx_date,
                amount=tx_amount,
                merchant=merchant,
                payee_vpa=vpa,
                utr_ref=utr,
                tx_type=tx_type,
                raw_narration=narration[:300],
            )
        )

    return parsed


def parse_csv_bytes(data: bytes) -> list[ParsedStatementRow]:
    text: str | None = None
    for enc in ("utf-8-sig", "utf-8", "latin-1"):
        try:
            text = data.decode(enc)
            break
        except UnicodeDecodeError:
            continue
    if text is None:
        raise ApiError(422, "UNREADABLE_FILE", "Could not decode CSV file encoding.")

    reader = csv.reader(io.StringIO(text))
    rows: list[list[object]] = [list(r) for r in reader]
    return _parse_tabular_rows(rows)


def parse_xlsx_bytes(data: bytes) -> list[ParsedStatementRow]:
    try:
        wb = openpyxl.load_workbook(io.BytesIO(data), read_only=True, data_only=True)
    except Exception as exc:
        raise ApiError(422, "INVALID_EXCEL", f"Could not open Excel file: {exc}") from exc

    all_rows: list[ParsedStatementRow] = []
    for sheet in wb.worksheets:
        sheet_rows = [list(r) for r in sheet.iter_rows(values_only=True)]
        all_rows.extend(_parse_tabular_rows(sheet_rows))
    wb.close()
    return all_rows


def _try_decrypt_pdf(reader: PdfReader, password: str | None) -> bool:
    candidates: list[str] = [""]
    if password is not None:
        raw = password
        trimmed = password.strip()
        for variant in (raw, trimmed, trimmed.upper(), trimmed.lower()):
            if variant not in candidates:
                candidates.append(variant)

    for candidate in candidates:
        try:
            status = reader.decrypt(candidate)
            if status != 0:
                return True
        except DependencyError as exc:
            raise ApiError(
                500,
                "MISSING_PDF_CRYPTO",
                "Server needs the 'cryptography' package installed to unlock AES-encrypted PDFs.",
            ) from exc
        except Exception:
            continue
    return False

def _page_texts(
    reader: PdfReader,
    use_layout_mode: bool,
    deadline: float,
    progress_cb: "ProgressCallback | None",
    label: str,
) -> list[str]:
    texts: list[str] = []
    total = len(reader.pages)

    for index, page in enumerate(reader.pages):
        if time.monotonic() > deadline:
            raise ApiError(
                422,
                "PDF_TOO_LARGE",
                "This statement is too large to read in one go. "
                "Please download a shorter date range, or use the CSV/Excel version.",
            )
        try:
            if use_layout_mode:
                try:
                    text = page.extract_text(extraction_mode="layout") or ""
                except DependencyError:
                    raise
                except Exception:
                    text = page.extract_text() or ""
            else:
                text = page.extract_text() or ""
        except DependencyError:
            raise
        except Exception:
            logger.warning("PDF page %s could not be read", index + 1, exc_info=True)
            text = ""

        texts.append(text)
        if progress_cb is not None:
            try:
                progress_cb(index + 1, total, label)
            except Exception:  # progress reporting must never break parsing
                pass

    return texts


def _rows_from_texts(page_texts: list[str]) -> tuple[list[ParsedStatementRow], int]:
    logical_lines: list[str] = []
    total_extracted_chars = 0

    for page_text in page_texts:
        total_extracted_chars += len(page_text.strip())
        for raw_line in page_text.splitlines():
            line = re.sub(r"\s+", " ", raw_line).strip()
            if not line:
                continue
            if _LEADING_DATE_RE.match(line):
                logical_lines.append(line)
            elif logical_lines:
                lower_line = line.lower()
                if any(
                    skip in lower_line
                    for skip in (
                        "statement of account",
                        "page ",
                        "opening balance",
                        "closing balance",
                        "generated on",
                        "registered office",
                        "total debit",
                        "total credit",
                    )
                ):
                    continue
                logical_lines[-1] = f"{logical_lines[-1]} {line}"

    parsed: list[ParsedStatementRow] = []
    prev_balance: Decimal | None = None

    for line in logical_lines:
        m_date = _LEADING_DATE_RE.match(line)
        if not m_date:
            continue
        tx_date = parse_date_value(m_date.group(1))
        if tx_date is None:
            continue

        rest = line[m_date.end() :].strip()
        m_val_date = _LEADING_DATE_RE.match(rest)
        if m_val_date and parse_date_value(m_val_date.group(1)) is not None:
            rest = rest[m_val_date.end() :].strip()

        amounts = list(_AMOUNT_TOKEN_RE.finditer(rest))
        if not amounts:
            continue

        narration = rest[: amounts[0].start()].strip()
        if len(narration) < 2:
            continue

        lower_rest = rest.lower()
        num_vals: list[tuple[Decimal, str]] = []
        for am in amounts:
            dec = parse_decimal_amount(am.group(1))
            tag = (am.group(2) or "").strip().lower()
            if dec is not None:
                num_vals.append((dec, tag))
        if not num_vals:
            continue

        first_amt, first_tag = num_vals[0]
        cur_balance: Decimal | None = num_vals[-1][0] if len(num_vals) >= 2 else None

        is_credit = first_tag == "cr" or any(m in lower_rest for m in _CREDIT_MARKERS)

        if not is_credit and prev_balance is not None and cur_balance is not None:
            if cur_balance == (prev_balance + first_amt).quantize(Decimal("0.01")):
                is_credit = True

        if cur_balance is not None:
            prev_balance = cur_balance

        tx_type = "income" if is_credit else "expense"
        if tx_type == "expense" and any(m in lower_rest for m in _ATM_OR_SELF_MARKERS):
            tx_type = "moved"

        tx_amount = first_amt
        if tx_amount <= 0 or tx_amount > Decimal("10000000"):
            continue

        merchant, vpa, utr = extract_narration_details(narration)
        parsed.append(
            ParsedStatementRow(
                occurred_date=tx_date,
                amount=tx_amount,
                merchant=merchant,
                payee_vpa=vpa,
                utr_ref=utr,
                tx_type=tx_type,
                raw_narration=narration[:300],
            )
        )

    return parsed, total_extracted_chars


def parse_pdf_bytes(
    data: bytes,
    password: str | None = None,
    progress_cb: "ProgressCallback | None" = None,
) -> list[ParsedStatementRow]:
    try:
        reader = PdfReader(io.BytesIO(data))
    except Exception as exc:
        raise ApiError(422, "INVALID_PDF", f"Could not read PDF file: {exc}") from exc

    if reader.is_encrypted:
        unlocked = _try_decrypt_pdf(reader, password)
        if not unlocked:
            if not password:
                raise ApiError(
                    422,
                    "PDF_PASSWORD_REQUIRED",
                    "This bank statement PDF is password-protected. Please enter its password.",
                )
            raise ApiError(
                422,
                "INVALID_PDF_PASSWORD",
                "Incorrect PDF password. Try the exact password format from your bank email.",
            )

    try:
        total_pages = len(reader.pages)
    except Exception as exc:
        raise ApiError(422, "INVALID_PDF", f"Could not read PDF pages: {exc}") from exc

    if total_pages > MAX_PDF_PAGES:
        raise ApiError(
            422,
            "PDF_TOO_LARGE",
            f"This statement has {total_pages} pages (limit is {MAX_PDF_PAGES}). "
            "Please download a shorter date range.",
        )

    deadline = time.monotonic() + PDF_TIME_BUDGET_SECONDS
    parsed: list[ParsedStatementRow] = []
    total_chars = 0

    try:
        texts = _page_texts(reader, False, deadline, progress_cb, "Reading pages")
        parsed, total_chars = _rows_from_texts(texts)
        if not parsed and total_chars >= 30:
            texts = _page_texts(
                reader, True, deadline, progress_cb, "Re-reading page layout"
            )
            parsed, _ = _rows_from_texts(texts)
    except ApiError:
        raise
    except DependencyError as exc:
        raise ApiError(
            500,
            "MISSING_PDF_CRYPTO",
            "Server needs the 'cryptography' package installed to read AES-encrypted PDFs.",
        ) from exc
    except Exception as exc:
        logger.exception("PDF statement parsing failed")
        raise ApiError(
            422,
            "PDF_PARSE_FAILED",
            "We couldn't read this PDF's layout. Please try the CSV/Excel version from netbanking.",
        ) from exc

    if total_chars < 30:
        raise ApiError(
            422,
            "SCANNED_PDF_UNSUPPORTED",
            "This PDF has no selectable text (it looks like a scanned image). Download the digital PDF or CSV/Excel statement from netbanking.",
        )

    return parsed

def verify_pdf_access(data: bytes, password: str | None = None) -> int:
    """Validate PDF readability, password, and page limit. Returns page count."""
    try:
        reader = PdfReader(io.BytesIO(data))
    except Exception as exc:
        raise ApiError(422, "INVALID_PDF", f"Could not read PDF file: {exc}") from exc

    if reader.is_encrypted:
        if not _try_decrypt_pdf(reader, password):
            if not password:
                raise ApiError(
                    422,
                    "PDF_PASSWORD_REQUIRED",
                    "This bank statement PDF is password-protected. Please enter its password.",
                )
            raise ApiError(
                422,
                "INVALID_PDF_PASSWORD",
                "Incorrect PDF password. Try the exact password format from your bank email.",
            )

    try:
        total_pages = len(reader.pages)
    except Exception as exc:
        raise ApiError(422, "INVALID_PDF", f"Could not read PDF pages: {exc}") from exc

    if total_pages > MAX_PDF_PAGES:
        raise ApiError(
            422,
            "PDF_TOO_LARGE",
            f"This statement has {total_pages} pages (limit is {MAX_PDF_PAGES}). "
            "Please download a shorter date range.",
        )
    return total_pages

def parse_bank_statement(
    filename: str,
    data: bytes,
    password: str | None = None,
    progress_cb: "ProgressCallback | None" = None,
) -> tuple[str, list[ParsedStatementRow]]:
    lower_name = filename.lower().strip()
    if lower_name.endswith(".pdf"):
        return "pdf", parse_pdf_bytes(data, password=password, progress_cb=progress_cb)
    if lower_name.endswith(".csv"):
        return "csv", parse_csv_bytes(data)
    if lower_name.endswith(".xlsx"):
        return "xlsx", parse_xlsx_bytes(data)

    raise ApiError(
        422,
        "UNSUPPORTED_FORMAT",
        "Please upload a PDF (.pdf), CSV (.csv), or Excel (.xlsx) bank statement.",
    )