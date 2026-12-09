import React from "react";
import { createRoot } from "react-dom/client";
import App from "./App";
import Sticky from "./Sticky";
import "./style.css";
function applySavedAppearance() {
  try {
    document.documentElement.dataset.appearance = localStorage.getItem("island.appearance") === "light" ? "light" : "dark";
  } catch { /* The stylesheet defaults to dark clay. */ }
}
applySavedAppearance();
window.addEventListener("storage", event => {
  if (event.key === "island.appearance") applySavedAppearance();
});
createRoot(document.getElementById("root")!).render(<React.StrictMode>{new URLSearchParams(location.search).get("sticky") ? <Sticky id={new URLSearchParams(location.search).get("sticky")!}/> : <App/>}</React.StrictMode>);
