// Kleines Frontend für die Task-API – ohne Framework, ohne Build-Schritt.
// Die Seite wird von derselben API ausgeliefert (/app/), darum reichen
// relative Adressen wie "/api/tasks" – kein CORS, keine extra Konfiguration.

const API = "/api/tasks";
const PRIORITY = { LOW: "niedrig", MEDIUM: "mittel", HIGH: "hoch" };

const list = document.querySelector("#tasks");
const empty = document.querySelector("#empty");
const form = document.querySelector("#new-task");
const message = document.querySelector("#message");
const filter = document.querySelector("#filter");

let allTasks = [];

// Fehlertext aus der Antwort holen: "Problem Details" (detail) oder FastAPI-Validierung (detail[])
async function errorText(response) {
  try {
    const body = await response.json();
    if (Array.isArray(body.detail)) return body.detail.map((d) => d.msg).join(", ");
    return body.detail || body.title || response.statusText;
  } catch {
    return response.statusText;
  }
}

async function request(url, options = {}) {
  const response = await fetch(url, {
    headers: { "Content-Type": "application/json" },
    ...options,
  });
  if (!response.ok) throw new Error(`${response.status}: ${await errorText(response)}`);
  return response.status === 204 ? null : response.json();
}

function show(text, isError = false) {
  message.textContent = text;
  message.className = isError ? "error" : "ok";
}

// Eine Aufgabe als Listeneintrag bauen. textContent statt innerHTML:
// Eingaben werden nie als HTML ausgeführt (Schutz vor Cross-Site-Scripting).
function renderTask(task) {
  const li = document.createElement("li");
  li.className = task.completed ? "done" : "";

  const check = document.createElement("input");
  check.type = "checkbox";
  check.checked = task.completed;
  check.title = "erledigt";
  check.addEventListener("change", () => setCompleted(task.id, check.checked));

  const text = document.createElement("div");
  text.className = "text";
  const title = document.createElement("strong");
  title.textContent = task.title;
  const meta = document.createElement("small");
  const due = task.dueDate ? ` · fällig ${task.dueDate.split("-").reverse().join(".")}` : "";
  meta.textContent = `#${task.id} · ${PRIORITY[task.priority] ?? task.priority}${due}`;
  text.append(title, meta);
  if (task.description) {
    const desc = document.createElement("p");
    desc.textContent = task.description;
    text.append(desc);
  }

  const prio = document.createElement("span");
  prio.className = `prio ${task.priority.toLowerCase()}`;

  const del = document.createElement("button");
  del.textContent = "Löschen";
  del.className = "secondary";
  del.addEventListener("click", () => removeTask(task.id));

  li.append(prio, check, text, del);
  return li;
}

function render() {
  const term = filter.value.trim().toLowerCase();
  const visible = allTasks.filter((t) => t.title.toLowerCase().includes(term));
  list.replaceChildren(...visible.map(renderTask));
  empty.hidden = allTasks.length > 0;
}

async function loadTasks() {
  try {
    allTasks = await request(`${API}?limit=100`);
    render();
  } catch (error) {
    show(`Liste konnte nicht geladen werden – ${error.message}`, true);
  }
}

async function setCompleted(id, completed) {
  try {
    await request(`${API}/${id}/completion`, {
      method: "PATCH",
      body: JSON.stringify({ completed }),
    });
    await loadTasks();
  } catch (error) {
    show(error.message, true);
  }
}

async function removeTask(id) {
  if (!confirm(`Aufgabe #${id} wirklich löschen?`)) return;
  try {
    await request(`${API}/${id}`, { method: "DELETE" });
    show(`Aufgabe #${id} gelöscht.`);
    await loadTasks();
  } catch (error) {
    show(error.message, true);
  }
}

form.addEventListener("submit", async (event) => {
  event.preventDefault();
  const data = Object.fromEntries(new FormData(form));
  const body = {
    title: data.title.trim(),
    description: data.description.trim() || null,
    priority: data.priority,
    dueDate: data.dueDate || null,
  };
  try {
    const task = await request(API, { method: "POST", body: JSON.stringify(body) });
    show(`Aufgabe #${task.id} angelegt.`);
    form.reset();
    await loadTasks();
  } catch (error) {
    show(error.message, true);
  }
});

filter.addEventListener("input", render);

async function loadStatus() {
  const badge = document.querySelector("#health");
  try {
    const health = await request("/api/health");
    badge.textContent = `API ${health.status} · DB ${health.database}`;
    badge.className = "badge up";
  } catch {
    badge.textContent = "API nicht erreichbar";
    badge.className = "badge down";
  }
  try {
    const spec = await request("/openapi.json");
    document.querySelector("#version").textContent = `Version ${spec.info.version}`;
  } catch {
    // Version ist nur Zusatzinfo
  }
}

loadStatus();
loadTasks();
