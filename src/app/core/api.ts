import { InjectionToken } from '@angular/core';

/**
 * Where Lens reaches llm-chatbot: the same address as Lens itself, under /api. In containers,
 * Lens's nginx passes /api/... on to llm-chatbot; with `npm start`, the dev server does
 * (proxy.conf.json). So Lens works from any machine's address, and the browser never calls
 * another origin. The UI never calls the review service directly.
 */
export const API_BASE_URL = new InjectionToken<string>('API_BASE_URL', {
  providedIn: 'root',
  factory: () => '/api',
});
