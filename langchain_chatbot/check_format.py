from langchain_community.document_loaders import PyPDFLoader

files_to_check = {
    "Constitution": "constitution.pdf",
    "PPC": "ppc.pdf",
    "CrPC": "crpc.pdf",
    "CPC": "cpc.pdf",
}

for label, path in files_to_check.items():
    print(f"\n\n========== {label} ({path}) ==========")
    try:
        loader = PyPDFLoader(path)
        pages = loader.load()
        full_text = "\n".join([p.page_content for p in pages])
        print(full_text[:1200])
    except Exception as e:
        print(f"ERROR loading {path}: {e}")