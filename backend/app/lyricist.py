import os
import openai
openai.api_key = os.getenv("OPENAI_API_KEY")

def generate_lyrics_stub(notes, mood="neutral"):
    prompt = f"Write 4 singable short lines (2 phrases) with mood: {mood} and simple language."
    resp = openai.ChatCompletion.create(
        model="gpt-4",
        messages=[{"role":"system","content":"You are a songwriter."},
                  {"role":"user","content":prompt}],
        max_tokens=120,
        n=1,
        temperature=0.8
    )
    text = resp["choices"][0]["message"]["content"]
    return {"raw": text}
