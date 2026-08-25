from langchain_google_genai import ChatGoogleGenerativeAI
from dotenv import load_dotenv

load_dotenv()

llm = ChatGoogleGenerativeAI(model="gemini-3.6-flash")
response = llm.invoke("Salam, ek chhota sa joke suna do")
print(response.content)