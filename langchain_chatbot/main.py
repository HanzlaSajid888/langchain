import os
import re
import requests
import sqlite3
from datetime import datetime
from fastapi import FastAPI, UploadFile, File
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field
from dotenv import load_dotenv
from langchain_community.document_loaders import PyPDFLoader
from langchain_text_splitters import RecursiveCharacterTextSplitter
from langchain_google_genai import ChatGoogleGenerativeAI
from langchain_groq import ChatGroq
from langchain_huggingface import HuggingFaceEmbeddings
from langchain_chroma import Chroma
from langchain_core.tools import tool
from langchain_core.documents import Document
from langgraph.graph import StateGraph, END
from typing import TypedDict, List
import shutil

load_dotenv()

app = FastAPI()
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)

# Groq as primary, Gemini as fallback (as per user request to keep Gemini alive)
gemini_llm = ChatGoogleGenerativeAI(model="gemini-3.6-flash")
try:
    groq_llm = ChatGroq(model="qwen/qwen3.6-27b")
    llm = groq_llm.with_fallbacks([gemini_llm])
except Exception:
    llm = gemini_llm

# ---------- Database Setup ----------
conn = sqlite3.connect("chat_history.db", check_same_thread=False)
cursor = conn.cursor()
# We use vault_records instead of the old messages table
cursor.execute("""
    CREATE TABLE IF NOT EXISTS vault_records (
        id TEXT PRIMARY KEY,
        type TEXT,
        date TEXT,
        title TEXT,
        subtitle TEXT,
        snippet TEXT,
        tags TEXT,
        content TEXT
    )
""")
conn.commit()



# ---------- RAG Setup (existing general knowledge base — untouched) ----------
embeddings = HuggingFaceEmbeddings(model_name="sentence-transformers/all-MiniLM-L6-v2")

vectorstore = Chroma(
    collection_name="general_docs",
    embedding_function=embeddings,
    persist_directory="./chroma_db",
)
splitter = RecursiveCharacterTextSplitter(chunk_size=1000, chunk_overlap=150)

if vectorstore._collection.count() == 0:
    loader = PyPDFLoader("data.pdf")
    pages = loader.load()
    chunks = splitter.split_documents(pages)
    vectorstore.add_documents(chunks)
    print(f"PDF loaded: {len(pages)} pages, split into {len(chunks)} chunks, stored in Chroma.")
else:
    print(f"General knowledge base already has {vectorstore._collection.count()} chunks — skipping re-embed.")


# ---------- NEW: Law RAG Setup (Constitution, PPC, CrPC, CPC) ----------
def load_and_chunk_legal_doc(pdf_path: str, law_name: str, unit_label: str = "Section"):
    """
    Splits a legal PDF on numbered heading boundaries (e.g. "25." or "9A.").
    unit_label is used only for metadata tagging ("Article" for Constitution, "Section" for codes) —
    the actual documents don't print that word, just the number.
    """
    legal_loader = PyPDFLoader(pdf_path)
    legal_pages = legal_loader.load()
    full_text = "\n".join([p.page_content for p in legal_pages])

    # Matches a line starting with a number (optionally with a letter suffix like "9A."), followed by a period
    pattern = r"(?=\n\s*\d{1,3}[A-Z]?\.\s)"
    raw_chunks = re.split(pattern, full_text)

    documents = []
    for chunk in raw_chunks:
        chunk = chunk.strip()
        if not chunk:
            continue
        match = re.match(r"(\d{1,3}[A-Z]?)\.\s", chunk)
        number = match.group(1) if match else "unknown"
        documents.append(Document(
            page_content=chunk,
            metadata={
                "law_name": law_name,      # "Constitution", "PPC", "CrPC", "CPC"
                "unit_label": unit_label,  # "Article" or "Section"
                "unit_number": number,     # e.g. "302", "25", "9A"
                "doc_type": "statute",     # vs. "case_law" for future case judgments
            }
        ))

    print(f"  -> {law_name}: {len(raw_chunks)} raw splits, {len(documents)} chunks kept")
    if len(documents) <= 2:
        print(f"  !! WARNING: {law_name} produced very few chunks — check the PDF's actual formatting.")

    return documents


# NOTE: place constitution.pdf, ppc.pdf, crpc.pdf, cpc.pdf in the same folder as this file
law_vectorstore = Chroma(
    collection_name="law_docs",
    embedding_function=embeddings,
    persist_directory="./chroma_db",
)

if law_vectorstore._collection.count() == 0:
    law_docs = []
    law_docs += load_and_chunk_legal_doc("constitution.pdf", "Constitution", "Article")
    law_docs += load_and_chunk_legal_doc("ppc.pdf", "PPC", "Section")
    law_docs += load_and_chunk_legal_doc("crpc.pdf", "CrPC", "Section")
    law_docs += load_and_chunk_legal_doc("cpc.pdf", "CPC", "Section")

    print(f"Total law chunks to embed: {len(law_docs)}")
    law_vectorstore.add_documents(law_docs)  # local model — no rate limit, no batching needed
    print(f"Law documents loaded: {len(law_docs)} chunks stored in 'law_docs' collection.")
else:
    print(f"Law knowledge base already has {law_vectorstore._collection.count()} chunks — skipping re-embed.")


def load_and_chunk_case_law(pdf_path: str, case_name: str, citation: str = ""):
    """
    Case judgments are narrative text, not numbered like statutes — so they're chunked with a
    generic recursive splitter instead of the numbered-heading regex used for statutes.
    """
    case_loader = PyPDFLoader(pdf_path)
    case_pages = case_loader.load()
    case_splitter = RecursiveCharacterTextSplitter(chunk_size=1000, chunk_overlap=150)
    case_chunks = case_splitter.split_documents(case_pages)

    documents = []
    for chunk in case_chunks:
        documents.append(Document(
            page_content=chunk.page_content,
            metadata={
                "law_name": case_name,
                "unit_label": "Case",
                "unit_number": citation,
                "doc_type": "case_law",
            }
        ))
    print(f"  -> {case_name}: {len(documents)} chunks")
    return documents


# NOTE: place asma_jilani.pdf and liaquat_hussain.pdf in the same folder as this file
existing_case_law = law_vectorstore._collection.get(where={"doc_type": "case_law"}, limit=1)
if not existing_case_law["ids"]:
    case_docs = []
    case_docs += load_and_chunk_case_law("asma_jilani.pdf", "Asma Jilani v. Government of Punjab", "PLD 1972 SC 139")
    case_docs += load_and_chunk_case_law("liaquat_hussain.pdf", "Sh. Liaquat Hussain v. Federation of Pakistan", "PLD 1999 SC 504")

    print(f"Total case law chunks to embed: {len(case_docs)}")
    law_vectorstore.add_documents(case_docs)
    print(f"Case law loaded: {len(case_docs)} chunks added to 'law_docs' collection.")
else:
    print("Case law already present in 'law_docs' collection — skipping re-embed.")


# ---------- Tool 1: Weather ----------
@tool
def get_weather(city: str) -> str:
    """Get the current live weather and temperature for a given city name."""
    api_key = os.getenv("WEATHER_API_KEY")
    url = (f"https://api.openweathermap.org/data/2.5/weather"
           f"?q={city}&appid={api_key}&units=metric")
    response = requests.get(url)
    data = response.json()
    if response.status_code == 200:
        temp = data['main']['temp']
        description = data['weather'][0]['description']
        return f"The current temperature in {city} is {temp}C with {description}."
    else:
        return "Sorry, I couldn't fetch the weather information for that city."


# ---------- Tool 2: Document Search (RAG) ----------
@tool
def search_document(query: str) -> str:
    """Search the uploaded documents to answer questions about their content, characters, or events."""
    relevant_docs = vectorstore.similarity_search(query, k=3)
    context = "\n\n".join([doc.page_content for doc in relevant_docs])
    return context


# ---------- NEW Tool 3: Law Document Search (RAG) ----------
@tool
def search_law_document(query: str) -> str:
    """Search the Pakistani Constitution, PPC, CrPC, and CPC to answer law student questions about
    Articles, Sections, or legal concepts. Do NOT use this for case briefs/summaries — use
    generate_case_brief for those instead."""
    print(f"\n[RAG TRIGGERED] search_law_document called with query: '{query}'\n")
    relevant_docs = law_vectorstore.similarity_search(query, k=3)
    context = "\n\n".join([
        f"[{doc.metadata['law_name']} {doc.metadata['unit_label']} {doc.metadata['unit_number']}]\n{doc.page_content}"
        for doc in relevant_docs
    ])
    print(f"[RAG RETRIEVED]\n{context[:500]}...\n")
    return context


# ---------- NEW Tool 4: Case Brief Generator ----------
@tool
def generate_case_brief(case_name: str) -> str:
    """Generate a structured case brief (Facts, Issue, Holding, Reasoning) for a named court case.
    Use this ONLY when the student explicitly asks for a case brief, case summary, or asks you to
    summarize/brief a specific named case — not for general legal questions."""
    print(f"\n[CASE BRIEF TRIGGERED] generate_case_brief called for: '{case_name}'\n")
    relevant_docs = law_vectorstore.similarity_search(case_name, k=4)

    # Hard, code-level check — don't trust the LLM alone to admit when data is missing.
    # Also verify the retrieved case_law chunk actually matches the requested case (not just
    # that SOME case exists in the dataset — otherwise an unrelated case's chunks could pass this check).
    def extract_party_name(name: str) -> str:
        cleaned = name.split(" v.")[0].split(" vs.")[0].replace("Sh.", "").strip()
        # Strip common trailing noise words the LLM sometimes adds (e.g. "Asma Jilani case")
        for noise in [" case", " matter", " judgment", " judgement", " ruling", " decision"]:
            if cleaned.lower().endswith(noise):
                cleaned = cleaned[: -len(noise)]
        return cleaned.strip().lower()

    query_party = extract_party_name(case_name)
    has_case_law = any(
        doc.metadata.get("doc_type") == "case_law"
        and query_party in doc.metadata.get("law_name", "").lower()
        for doc in relevant_docs
    )
    if not has_case_law:
        print(f"[CASE BRIEF] No matching case_law chunks found for '{case_name}' — will fall back to "
              f"LLM's own (labeled, unverified) knowledge.")
        return "___NO_CASE_DATA___"

    context = "\n\n".join([
        f"[{doc.metadata['law_name']} {doc.metadata['unit_label']} {doc.metadata['unit_number']}]\n{doc.page_content}"
        for doc in relevant_docs
    ])
    return context


class CaseBrief(BaseModel):
    facts: str = Field(description=(
        "The facts of the case, based ONLY on the retrieved context provided. "
        "If not available in the context, write exactly: 'Not available in the provided documents.'"
    ))
    issue: str = Field(description=(
        "The legal issue(s) the case addresses, based ONLY on the retrieved context provided. "
        "If not available in the context, write exactly: 'Not available in the provided documents.'"
    ))
    holding: str = Field(description=(
        "The court's holding/decision, based ONLY on the retrieved context provided. "
        "If not available in the context, write exactly: 'Not available in the provided documents.'"
    ))
    reasoning: str = Field(description=(
        "The court's reasoning behind the holding, based ONLY on the retrieved context provided. "
        "If not available in the context, write exactly: 'Not available in the provided documents.'"
    ))


# ---------- Bind tools to the LLM ----------
tools = [get_weather, search_document, search_law_document, generate_case_brief]

try:
    case_brief_llm = groq_llm.with_structured_output(CaseBrief).with_fallbacks([gemini_llm.with_structured_output(CaseBrief)])
    llm_with_tools = groq_llm.bind_tools(tools).with_fallbacks([gemini_llm.bind_tools(tools)])
except Exception:
    case_brief_llm = gemini_llm.with_structured_output(CaseBrief)
    llm_with_tools = gemini_llm.bind_tools(tools)

tool_map = {
    "get_weather": get_weather,
    "search_document": search_document,
    "search_law_document": search_law_document,
    "generate_case_brief": generate_case_brief,
}


SYSTEM_PROMPT = """You are a helpful assistant that can discuss general topics, check the weather, search \
uploaded documents, and act as a study companion for Pakistani law students.

For law-related questions specifically:
1. For ANY question about Pakistani law, Articles, Sections, or legal concepts, use the search_law_document \
tool — never answer legal questions from your own general knowledge, since your law knowledge base is \
limited to what's in these tools.
2. If the student asks for a "case brief", "briefing", "summary of a case", or to "brief"/"summarize" a \
named case, you MUST use the generate_case_brief tool instead of search_law_document — even if the case \
name alone looks like a normal search query.
3. This is an educational/portfolio project, not a source of legal advice. If asked something that sounds \
like a request for real legal advice (e.g. "should I sue my landlord"), remind the student this is a study \
tool, not a substitute for a real lawyer.
4. If your law tools don't return relevant information for a question, say so honestly instead of guessing.

For everything else (weather, general document questions, casual conversation), respond normally."""


class ChatRequest(BaseModel):
    message: str
    session_id: str


from fastapi import BackgroundTasks
import pytesseract
from pdf2image import convert_from_path
from langchain_community.document_loaders import Docx2txtLoader, TextLoader

def process_pdf_background(file_path: str, filename: str):
    filename_lower = filename.lower()
    if filename_lower.endswith('.docx'):
        loader = Docx2txtLoader(file_path)
        pages = loader.load()
        print(f"DOCX file detected for {filename}.")
    elif filename_lower.endswith('.txt'):
        loader = TextLoader(file_path, encoding='utf-8')
        pages = loader.load()
        print(f"TXT file detected for {filename}.")
    else:
        # Default to PDF
        loader = PyPDFLoader(file_path)
        pages = loader.load()
        
        # Check if first page has almost no text (Scanned PDF)
        if len(pages) > 0 and len(pages[0].page_content.strip()) < 50:
            print(f"Scanned PDF detected for {filename}. Starting OCR (this may take a few minutes)...")
            pages = []
            # Specify poppler path downloaded earlier, specify tesseract path
            pytesseract.pytesseract.tesseract_cmd = r"C:\Program Files\Tesseract-OCR\tesseract.exe"
            images = convert_from_path(file_path, poppler_path=r"C:\poppler\poppler-24.02.0\Library\bin")
            for i, img in enumerate(images):
                text = pytesseract.image_to_string(img)
                pages.append(Document(page_content=text, metadata={"source": filename, "page": i}))
        else:
            print(f"Text-based PDF detected for {filename}.")
        
    new_chunks = splitter.split_documents(pages)
    vectorstore.add_documents(new_chunks)
    print(f"Finished processing {filename}. {len(new_chunks)} chunks added.")


# ---------- Upload Endpoint ----------
@app.post("/upload")
async def upload_document(file: UploadFile = File(...), background_tasks: BackgroundTasks = BackgroundTasks()):
    file_path = f"uploaded_{file.filename}"

    with open(file_path, "wb") as buffer:
        shutil.copyfileobj(file.file, buffer)

    # Process file in background to avoid browser timeout
    background_tasks.add_task(process_pdf_background, file_path, file.filename)

    return {"message": f"{file.filename} uploaded. OCR and processing started in background."}


# ---------- Chat Endpoint ----------
@app.post("/chat")
def chat(request: ChatRequest):
    user_input = request.message
    session_id = request.session_id

    # --- FAST PATH OPTIMIZATION ---
    # The LLM is very slow (takes ~55s per call). To prevent 2-minute delays,
    # we use a fast-path regex to detect obvious law questions and skip the first LLM call.
    law_keywords = [r"\barticle\b", r"\bsection\b", r"\bkya hai\b", r"\bconstitution\b", r"\blaw\b", r"\bppc\b", r"\bcrpc\b", r"\bcpc\b"]
    is_law_query = any(re.search(kw, user_input.lower()) for kw in law_keywords)
    is_case_brief = any(re.search(kw, user_input.lower()) for kw in [r"\bcase\b", r"\bbrief\b", r"\bsummarize\b"])

    if is_law_query and not is_case_brief:
        tool_result = search_law_document.invoke({"query": user_input})
        final_prompt = f"""The user asked: {user_input}
Tool used: search_law_document
Tool result: {tool_result}

Give a short, clear answer to the user based on this result. If the tool used was search_law_document, cite the Article/Section number in your answer."""
        final_response = llm.invoke(final_prompt)
        reply = (final_response.content if isinstance(final_response.content, str) else final_response.content[0].get("text", ""))
        return {"reply": reply}

    # Step 1: LLM decides if a tool is needed (system prompt sets identity + tool-use rules)
    ai_response = llm_with_tools.invoke([
        {"role": "system", "content": SYSTEM_PROMPT},
        {"role": "user", "content": user_input},
    ])

    # Step 2: If LLM asked for a tool, run it and give the result back to the LLM
    if ai_response.tool_calls:
        tool_call = ai_response.tool_calls[0]
        tool_name = tool_call["name"]
        tool_args = tool_call["args"]

        selected_tool = tool_map[tool_name]
        tool_result = selected_tool.invoke(tool_args)

        if tool_name == "generate_case_brief":
            if tool_result == "___NO_CASE_DATA___":
                # Hybrid fallback
                fallback_prompt = f"""The user asked for a case brief on: {user_input}
You don't have this case in your verified document database. Using your own general knowledge, generate
a case brief with Facts, Issue, Holding, and Reasoning sections for this case, if you recognize it.
If you don't recognize this case at all, say so honestly instead of guessing."""
                fallback_response = llm.invoke(fallback_prompt)
                fallback_text = (fallback_response.content if isinstance(fallback_response.content, str) else fallback_response.content[0].get("text", ""))
                reply = ("⚠️ Note: This case isn't in my verified document database yet — the following is "
                          "from general AI knowledge and has NOT been verified against an official source. "
                          "Please confirm independently before relying on it.\n\n" + fallback_text)
                return {"reply": reply}

            # Structured output via Pydantic
            brief_prompt = f"""The user asked for a case brief on: {user_input}
Retrieved context:
{tool_result}

Fill in the case brief fields based ONLY on this context. Do not use outside knowledge."""
            brief = case_brief_llm.invoke(brief_prompt)
            reply = (f"**Facts:** {brief.facts}\n\n"
                     f"**Issue:** {brief.issue}\n\n"
                     f"**Holding:** {brief.holding}\n\n"
                     f"**Reasoning:** {brief.reasoning}")
            return {"reply": reply}

        final_prompt = f"""The user asked: {user_input}
Tool used: {tool_name}
Tool result: {tool_result}

Give a short, clear answer to the user based on this result. If the tool used was search_law_document, cite the Article/Section number in your answer."""
        final_response = llm.invoke(final_prompt)
        reply = (final_response.content if isinstance(final_response.content, str) else final_response.content[0].get("text", ""))
        return {"reply": reply}

    # No tool needed, LLM answered directly
    reply = (ai_response.content if isinstance(ai_response.content, str) else ai_response.content[0].get("text", "")) if ai_response.content else "..."
    return {"reply": reply}


import json

class VaultRecordModel(BaseModel):
    id: str
    type: str
    date: str
    title: str
    subtitle: str
    snippet: str
    tags: List[str]
    content: str

@app.get("/vault")
def get_vault_records():
    cursor.execute("SELECT id, type, date, title, subtitle, snippet, tags, content FROM vault_records ORDER BY date DESC")
    rows = cursor.fetchall()
    records = []
    for r in rows:
        records.append({
            "id": r[0],
            "type": r[1],
            "date": r[2],
            "title": r[3],
            "subtitle": r[4],
            "snippet": r[5],
            "tags": json.loads(r[6]),
            "content": r[7]
        })
    return {"records": records}

@app.post("/vault")
def save_vault_record(record: VaultRecordModel):
    # Upsert logic
    cursor.execute("SELECT id FROM vault_records WHERE id = ?", (record.id,))
    exists = cursor.fetchone()
    tags_str = json.dumps(record.tags)
    
    if exists:
        cursor.execute("""
            UPDATE vault_records 
            SET type = ?, date = ?, title = ?, subtitle = ?, snippet = ?, tags = ?, content = ?
            WHERE id = ?
        """, (record.type, record.date, record.title, record.subtitle, record.snippet, tags_str, record.content, record.id))
    else:
        cursor.execute("""
            INSERT INTO vault_records (id, type, date, title, subtitle, snippet, tags, content)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?)
        """, (record.id, record.type, record.date, record.title, record.subtitle, record.snippet, tags_str, record.content))
    conn.commit()
    return {"status": "success"}

@app.delete("/vault/{record_id}")
def delete_vault_record(record_id: str):
    cursor.execute("DELETE FROM vault_records WHERE id = ?", (record_id,))
    conn.commit()
    return {"status": "success"}


# ======================================================================
# ---------- Moot Court Mode (Phase 6) — separate endpoint, pure RAG ----------
# ======================================================================
# Unlike Case Brief Generator, this mode NEVER falls back to the LLM's own knowledge —
# every counter-question must be grounded in retrieved Constitution/PPC/CrPC/CPC/case content.

class MootCourtState(TypedDict):
    topic: str
    student_role: str              # "Petitioner" or "Respondent"
    history: List[dict]            # [{"role": "student"|"bot", "text": ...}]
    last_student_argument: str
    retrieved_context: str
    counter_question: str


def retrieve_node(state: MootCourtState) -> MootCourtState:
    query = state["last_student_argument"] or state["topic"]
    docs = law_vectorstore.similarity_search(query, k=3)
    context = "\n\n".join([
        f"[{d.metadata['law_name']} {d.metadata['unit_label']} {d.metadata['unit_number']}]\n{d.page_content}"
        for d in docs
    ])
    state["retrieved_context"] = context
    return state


def generate_node(state: MootCourtState) -> MootCourtState:
    history_text = "\n".join([f"{h['role']}: {h['text']}" for h in state["history"]]) or "(practice just starting)"
    
    # AI plays the opposite role of the student
    ai_role = "Respondent" if state["student_role"] == "Petitioner" else "Petitioner"
    
    prompt = f"""You are acting as the opposing counsel ({ai_role}) in a moot court practice session for a Pakistani law
student (who is the {state['student_role']}). Topic: {state['topic']}

Conversation so far:
{history_text}

Relevant law retrieved from the knowledge base (use ONLY this — do not use outside knowledge, even if you
know more about this topic):
{state['retrieved_context']}

Ask ONE sharp cross-question challenging the student's last point, grounded strictly in the retrieved law
above. Argue fiercely from the perspective of the {ai_role}. If the retrieved content isn't clearly relevant to the topic, ask a general clarifying question about
the topic instead of inventing legal specifics that aren't in the retrieved text."""
    response = llm.invoke(prompt)
    state["counter_question"] = (response.content if isinstance(response.content, str) else response.content[0].get("text", ""))
    return state


moot_court_graph = StateGraph(MootCourtState)
moot_court_graph.add_node("retrieve", retrieve_node)
moot_court_graph.add_node("generate", generate_node)
moot_court_graph.set_entry_point("retrieve")
moot_court_graph.add_edge("retrieve", "generate")
moot_court_graph.add_edge("generate", END)
moot_court_app = moot_court_graph.compile()

# In-memory store — one session per session_id. Resets when the server restarts.
moot_court_sessions: dict = {}


class MootCourtStartRequest(BaseModel):
    topic: str
    session_id: str
    student_role: str


class MootCourtRespondRequest(BaseModel):
    session_id: str
    argument: str

class MootCourtHintRequest(BaseModel):
    topic: str


@app.post("/moot-court/start")
def start_moot_court(request: MootCourtStartRequest):
    state: MootCourtState = {
        "topic": request.topic,
        "student_role": request.student_role,
        "history": [],
        "last_student_argument": "",
        "retrieved_context": "",
        "counter_question": "",
    }
    result = moot_court_app.invoke(state)
    result["history"].append({"role": "bot", "text": result["counter_question"]})
    moot_court_sessions[request.session_id] = result
    return {"question": result["counter_question"]}


@app.post("/moot-court/respond")
def respond_moot_court(request: MootCourtRespondRequest):
    if request.session_id not in moot_court_sessions:
        return {"error": "No active moot court session for this session_id. Call /moot-court/start first."}

    state = moot_court_sessions[request.session_id]
    state["history"].append({"role": "student", "text": request.argument})
    state["last_student_argument"] = request.argument

    result = moot_court_app.invoke(state)
    result["history"].append({"role": "bot", "text": result["counter_question"]})
    moot_court_sessions[request.session_id] = result
    return {"question": result["counter_question"]}

@app.post("/moot-court/hint")
def moot_court_hint(request: MootCourtHintRequest):
    docs = law_vectorstore.similarity_search(request.topic, k=2)
    context = "\n\n".join([d.page_content for d in docs])
    
    prompt = f"""You are a helpful law professor. The student is practicing a moot court case on the topic: '{request.topic}'.
Provide ONE short sentence giving a hint about a relevant legal case, article, or section based ONLY on this context:
{context}
Keep it very brief (1 sentence). Do not give the full answer, just a gentle pointer."""
    
    response = llm.invoke(prompt)
    return {"hint": (response.content if isinstance(response.content, str) else response.content[0].get("text", ""))}