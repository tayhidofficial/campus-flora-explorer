// Photo species ID proxy. Deploy: supabase functions deploy identify-plant
// Secret (never in app/GitHub): supabase secrets set PLANTNET_API_KEY=...
// Without the secret this returns empty results and the app falls
// back to manual species search.
Deno.serve(async (req) => {
  const key = Deno.env.get("PLANTNET_API_KEY");
  if (!key) return Response.json({ results: [], note: "not configured" });
  try {
    const { imageBase64 } = await req.json();
    const bytes = Uint8Array.from(atob(imageBase64), (c) => c.charCodeAt(0));
    const form = new FormData();
    form.append("images", new Blob([bytes], { type: "image/jpeg" }), "plant.jpg");
    form.append("organs", "auto");
    const res = await fetch(
      `https://my-api.plantnet.org/v2/identify/all?include-related-images=true&api-key=${key}&lang=en&nb-results=5`,
      { method: "POST", body: form },
    );
    if (!res.ok) return Response.json({ results: [] });
    const data = await res.json();
    const results = (data.results ?? []).map((r: any) => ({
      scientificName: r.species?.scientificNameWithoutAuthor ?? "",
      commonNames: r.species?.commonNames ?? [],
      family: r.species?.family?.scientificNameWithoutAuthor ?? "",
      genus: r.species?.genus?.scientificNameWithoutAuthor ?? "",
      score: r.score ?? 0,
      gbifId: r.gbif?.id ?? null,
      imageUrl: r.images?.[0]?.url?.m ?? r.images?.[0]?.url?.s ?? r.images?.[0]?.url?.o ?? "",
    })).filter((r: any) => r.scientificName);
    return Response.json({ results });
  } catch (_) {
    return Response.json({ results: [] });
  }
});
