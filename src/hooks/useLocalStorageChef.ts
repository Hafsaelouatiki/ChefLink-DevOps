import { useState } from "react";
import type { ApiChef } from "../types/api";

export function useLocalStorageChef() {
  const [chef] = useState<ApiChef | null>(() => {
    try {
      const stored = localStorage.getItem("chef");
      return stored ? JSON.parse(stored) as ApiChef : null;
    } catch {
      return null;
    }
  });

  return chef;
}
