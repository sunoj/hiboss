// Watching deadlines use server time and are independent of producer leases and task freshness.
// An observation must explicitly keep its deadline or request a new duration.
import { PanelFault } from './types';

export const DEFAULT_VISIBILITY_SECONDS = 3600;

export function validVisibilitySeconds(value: unknown): value is number {
  return typeof value === 'number' && Number.isInteger(value) && value >= 1 && value <= 86_400;
}

export function renewalSeconds(value: unknown): number | null {
  if (value === null || validVisibilitySeconds(value)) return value;
  throw new PanelFault('invalid_visibility', 422, 'renewForSeconds must be null or 1 to 86400 seconds');
}

export function visibleUntil(start: number, seconds: number): string {
  return new Date(start + seconds * 1000).toISOString();
}
