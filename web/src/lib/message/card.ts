// Reads a hiboss-card fence body only far enough to name it; the console shows a placeholder.
// Exports cardLabel: the first label in the card's tree, as the apps and push text use it.

type Json = Record<string, unknown>;

const isRecord = (value: unknown): value is Json =>
	typeof value === 'object' && value !== null && !Array.isArray(value);

export function cardLabel(body: string): string | null {
	let parsed: unknown;
	try { parsed = JSON.parse(body); } catch { return null; }
	if (!isRecord(parsed) || !isRecord(parsed.spec) || !isRecord(parsed.spec.elements)) return null;
	const elements = parsed.spec.elements;
	const seen = new Set<string>();
	const visit = (id: unknown): string | null => {
		if (typeof id !== 'string' || seen.has(id) || seen.size > 200) return null;
		seen.add(id);
		const element = elements[id];
		if (!isRecord(element)) return null;
		const label = isRecord(element.props) ? element.props.label : undefined;
		if (typeof label === 'string' && label.trim()) return label.trim();
		for (const child of Array.isArray(element.children) ? element.children : []) {
			const found = visit(child);
			if (found) return found;
		}
		return null;
	};
	return visit(parsed.spec.root);
}
