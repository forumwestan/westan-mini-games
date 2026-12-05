import { ajax } from "discourse/lib/ajax";

const BASE = "/mini-games";

// Chave única por clique: se a requisição for repetida (duplo clique, retry de rede),
// o servidor devolve a mesma rodada em vez de cobrar de novo.
export function newKey() {
  if (window.crypto?.randomUUID) {
    return window.crypto.randomUUID();
  }
  return `${Date.now()}-${Math.random().toString(36).slice(2, 12)}`;
}

export function getState() {
  return ajax(`${BASE}/state.json`);
}

export function post(path, data = {}) {
  return ajax(`${BASE}/${path}.json`, { type: "POST", data });
}

export function get(path, data = {}) {
  return ajax(`${BASE}/${path}.json`, { data });
}
