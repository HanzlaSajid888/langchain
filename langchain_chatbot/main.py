import os
import requests
import sqlite3
from datetime import datetime
from fastapi import FastAPI, UploadFile, File
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel
from dotenv import load_dotenv
from langchain_community.document_loaders import PyPDFLoader
from langchain_text_splitters import RecursiveCharacterTextSplitter
from langchain_google_genai import GoogleGenerativeAIEmbeddings, ChatGoogleGenerativeAI
from langchain_chroma import Chroma
from langchain_core.tools import tool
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
        sender TEXT,
        message TEXT,
        timestamp TEXT
    )
""")
conn.commit()


def save_message(sender, message):
    cursor.execute(
        "INSERT INTO messages (sender, message, timestamp) VALUES (?, ?, ?)",
        (sender, message, datetime.now().isoformat())
    )
    conn.commit()


# ---------- RAG Setup ----------
loader = PyPDFLoader("data.pdf")
pages = loader.load()

splitter = RecursiveCharacterTextSplitter(chunk_size=1000, chunk_overlap=150)
chunks = splitter.split_documents(pages)

embeddings = GoogleGenerativeAIEmbeddings(model="gemini-embedding-001")
vectorstore = Chroma.from_documents(chunks, embeddings)

print(f"PDF loaded: {len(pages)} pages, split into {len(chunks)} chunks, stored in Chroma.")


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


# ---------- Bind tools to the LLM ----------
tools = [get_weather, search_document]
llm_with_tools = llm.bind_tools(tools)

tool_map = {"get_weather": get_weather, "search_document": search_document}


class ChatRequest(BaseModel):
    message: str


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
    save_message("user", user_input)

    # Step 1: LLM decides if a tool is needed
    ai_response = llm_with_tools.invoke(user_input)

    # Step 2: If LLM asked for a tool, run it and give the result back to the LLM
    if ai_response.tool_calls:
        tool_call = ai_response.tool_calls[0]
        tool_name = tool_call["name"]
        tool_args = tool_call["args"]

        selected_tool = tool_map[tool_name]
        tool_result = selected_tool.invoke(tool_args)

        final_prompt = f"""The user asked: {user_input}
Tool used: {tool_name}
Tool result: {tool_result}

Give a short, clear answer to the user based on this result."""
        final_response = llm.invoke(final_prompt)
        reply = final_response.content[0]['text']
        save_message("bot", reply)
        return {"reply": reply}

    # No tool needed, LLM answered directly
    reply = ai_response.content[0]['text'] if ai_response.content else "..."
    save_message("bot", reply)
    return {"reply": reply}


# ---------- Chat History Endpoint ----------
@app.get("/history")
def get_history():
    cursor.execute("SELECT sender, message, timestamp FROM messages ORDER BY id ASC")
    rows = cursor.fetchall()
    return {"history": [{"sender": r[0], "message": r[1], "timestamp": r[2]} for r in rows]}