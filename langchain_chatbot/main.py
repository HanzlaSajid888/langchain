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

llm = ChatGoogleGenerativeAI(model="gemini-3.6-flash")

# ---------- Database Setup ----------
conn = sqlite3.connect("chat_history.db", check_same_thread=False)
cursor = conn.cursor()
cursor.execute("""
    CREATE TABLE IF NOT EXISTS messages (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        session_id TEXT,
        sender TEXT,
        message TEXT,
        timestamp TEXT
    )
""")
conn.commit()


def save_message(session_id, sender, message):
    cursor.execute(
        "INSERT INTO messages (session_id, sender, message, timestamp) VALUES (?, ?, ?, ?)",
        (session_id, sender, message, datetime.now().isoformat())
    )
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


case_brief_llm = llm.with_structured_output(CaseBrief)


# ---------- Bind tools to the LLM ----------
tools = [get_weather, search_document, search_law_document, generate_case_brief]
llm_with_tools = llm.bind_tools(tools)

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


# ---------- Upload Endpoint ----------
@app.post("/upload")
async def upload_document(file: UploadFile = File(...)):
    file_path = f"uploaded_{file.filename}"

    with open(file_path, "wb") as buffer:
        shutil.copyfileobj(file.file, buffer)

    new_loader = PyPDFLoader(file_path)
    new_pages = new_loader.load()
    new_chunks = splitter.split_documents(new_pages)

    vectorstore.add_documents(new_chunks)

    return {"message": f"{file.filename} uploaded and added to knowledge base ({len(new_chunks)} chunks)."}


# ---------- Chat Endpoint ----------
@app.post("/chat")
def chat(request: ChatRequest):
    user_input = request.message
    session_id = request.session_id
    save_message(session_id, "user", user_input)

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
                # Hybrid fallback: no verified data for this case, so let the LLM answer from its own
                # knowledge, but clearly label it as unverified so students don't mistake it for RAG output.
                fallback_prompt = f"""The user asked for a case brief on: {user_input}
You don't have this case in your verified document database. Using your own general knowledge, generate
a case brief with Facts, Issue, Holding, and Reasoning sections for this case, if you recognize it.
If you don't recognize this case at all, say so honestly instead of guessing."""
                fallback_response = llm.invoke(fallback_prompt)
                fallback_text = fallback_response.content[0]['text']
                reply = ("⚠️ Note: This case isn't in my verified document database yet — the following is "
                          "from general AI knowledge and has NOT been verified against an official source. "
                          "Please confirm independently before relying on it.\n\n" + fallback_text)
                save_message(session_id, "bot", reply)
                return {"reply": reply}

            # Structured output via Pydantic — the LLM is forced to return exactly these 4 fields,
            # instead of trusting it to follow a plain-text formatting instruction.
            brief_prompt = f"""The user asked for a case brief on: {user_input}
Retrieved context:
{tool_result}

Fill in the case brief fields based ONLY on this context. Do not use outside knowledge, even if you
recognize the case from your own training."""
            brief = case_brief_llm.invoke(brief_prompt)
            reply = (f"**Facts:** {brief.facts}\n\n"
                     f"**Issue:** {brief.issue}\n\n"
                     f"**Holding:** {brief.holding}\n\n"
                     f"**Reasoning:** {brief.reasoning}")
            save_message(session_id, "bot", reply)
            return {"reply": reply}

        final_prompt = f"""The user asked: {user_input}
Tool used: {tool_name}
Tool result: {tool_result}

Give a short, clear answer to the user based on this result. If the tool used was search_law_document, cite the Article/Section number in your answer."""
        final_response = llm.invoke(final_prompt)
        reply = final_response.content[0]['text']
        save_message(session_id, "bot", reply)
        return {"reply": reply}

    # No tool needed, LLM answered directly
    reply = ai_response.content[0]['text'] if ai_response.content else "..."
    save_message(session_id, "bot", reply)
    return {"reply": reply}


# ---------- Sessions List Endpoint ----------
@app.get("/sessions")
def get_sessions():
    cursor.execute("""
        SELECT session_id, MIN(message) as first_message, MIN(timestamp) as started_at
        FROM messages
        WHERE sender = 'user'
        GROUP BY session_id
        ORDER BY started_at DESC
    """)
    rows = cursor.fetchall()
    return {"sessions": [{"session_id": r[0], "title": r[1][:40], "started_at": r[2]} for r in rows]}


# ---------- Specific Session History Endpoint ----------
@app.get("/history/{session_id}")
def get_history(session_id: str):
    cursor.execute(
        "SELECT sender, message, timestamp FROM messages WHERE session_id = ? ORDER BY id ASC",
        (session_id,)
    )
    rows = cursor.fetchall()
    return {"history": [{"sender": r[0], "message": r[1], "timestamp": r[2]} for r in rows]}


# ======================================================================
# ---------- Moot Court Mode (Phase 6) — separate endpoint, pure RAG ----------
# ======================================================================
# Unlike Case Brief Generator, this mode NEVER falls back to the LLM's own knowledge —
# every counter-question must be grounded in retrieved Constitution/PPC/CrPC/CPC/case content.

class MootCourtState(TypedDict):
    topic: str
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
    prompt = f"""You are acting as opposing counsel in a moot court practice session for a Pakistani law
student. Topic: {state['topic']}

Conversation so far:
{history_text}

Relevant law retrieved from the knowledge base (use ONLY this — do not use outside knowledge, even if you
know more about this topic):
{state['retrieved_context']}

Ask ONE sharp cross-question challenging the student's last point, grounded strictly in the retrieved law
above. If the retrieved content isn't clearly relevant to the topic, ask a general clarifying question about
the topic instead of inventing legal specifics that aren't in the retrieved text."""
    response = llm.invoke(prompt)
    state["counter_question"] = response.content[0]['text']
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


class MootCourtRespondRequest(BaseModel):
    session_id: str
    argument: str


@app.post("/moot-court/start")
def start_moot_court(request: MootCourtStartRequest):
    state: MootCourtState = {
        "topic": request.topic,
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