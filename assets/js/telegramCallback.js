// Telegram sends the signed login in the fragment. Keep it out of request URLs.
if (location.pathname === "/sign-in" && location.hash.startsWith("#tgAuthResult=")) {
  const state = new URLSearchParams(location.search).get("state")
  const encoded = location.hash.slice("#tgAuthResult=".length).replaceAll("-", "+").replaceAll("_", "/")
  // Keep the callback state through the LiveView connection.
  history.replaceState(history.state, "", location.pathname + location.search)
  try {
    const data = JSON.parse(new TextDecoder().decode(Uint8Array.from(atob(encoded), c => c.charCodeAt(0))))
    const form = document.createElement("form")
    form.method = "post"
    form.action = "/login/telegram/callback"
    const add = (name, value) => {
      const field = document.createElement("input")
      Object.assign(field, {type: "hidden", name, value})
      form.append(field)
    }
    add("_csrf_token", document.querySelector("meta[name=csrf-token]").content)
    add("state", state)
    for (const [key, value] of Object.entries(data)) add("telegram[" + key + "]", value)
    document.body.append(form)
    form.submit()
  } catch {
    location.replace("/sign-in")
  }
} else if (location.pathname === "/sign-in" && new URLSearchParams(location.search).has("state")) {
  // A cancelled login or a reload has no fragment to submit.
  location.replace("/sign-in")
}
