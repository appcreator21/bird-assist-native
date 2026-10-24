# Bird Assist map file (`.birdmap`)

A Bird Assist map moves between devices and Apple Accounts as one file. Bird Assist never uploads it: it goes
only where the person sends it (Files, AirDrop, Messages, Mail).

- Extension: `.birdmap`
- Type: `com.matthuber.birdassist.map`, conforms to `public.json` (declared in `BirdAssistInfo.plist`, so opening
  the file opens Bird Assist)
- MIME type: `application/vnd.birdassist.map+json`
- Contents: a [GeoJSON](https://datatracker.ietf.org/doc/html/rfc7946) `FeatureCollection`, UTF-8. Rename it to
  `.geojson` and it opens in geojson.io, QGIS, Felt, Mapbox and most other mapping tools.

## Example

```json
{
  "type": "FeatureCollection",
  "birdAssist": {
    "app": "bird-assist-map",
    "version": 1,
    "exported": "2026-10-24T01:05:04Z",
    "count": 1,
    "species": 1,
    "photos": false
  },
  "features": [
    {
      "type": "Feature",
      "id": "6F1B1E4A-3C55-4A39-9F57-2B1D0C1C9E10",
      "geometry": { "type": "Point", "coordinates": [-111.658533, 40.233844] },
      "properties": {
        "slug": "cyanocitta_cristata",
        "common": "Blue Jay",
        "scientific": "Cyanocitta cristata",
        "date": "2026-10-12T14:42:00Z",
        "note": "Two of them, calling from the oaks",
        "place": "Provo, Utah",
        "source": "manual",
        "kind": "photo"
      }
    }
  ]
}
```

## Fields

`birdAssist` (foreign member, ignored by other GeoJSON tools):

| Key | |
|---|---|
| `app` | always `"bird-assist-map"` |
| `version` | format version, `1`. A file with a higher version asks the person to update the app |
| `exported` | ISO 8601 time of export |
| `count`, `species` | number of sightings and of distinct birds |
| `photos` | whether any feature carries a `photo` |

Each feature is one sighting, a `Point` at `[longitude, latitude]` (GeoJSON order, 6 decimals). `id` is the
sighting's UUID; importing the same file twice adds nothing.

| Property | |
|---|---|
| `slug` | Bird Assist species id (`genus_species`, the photo model's labels) |
| `common`, `scientific` | names, for people and other apps |
| `date` | when it was seen, ISO 8601 |
| `note` | optional, the person's note |
| `place` | optional, nearest town named on the device ("Provo, Utah") |
| `source` | `scan`, `walk`, `photos`, `manual` or `import` |
| `kind` | optional, `photo` or `sound` |
| `photo` | optional, base64 JPEG (up to 720 px), only when "Include my photos" was on |

## Importing

- A `.birdmap` (or any GeoJSON `FeatureCollection`) is read point by point. Only `Point` features count.
- The bird is found by `slug`, then by `scientific`, `common`, `species` or `name` (case-insensitive), so a GeoJSON
  from another app with a `name` like "Blue Jay" works. Points with no bird Bird Assist knows are skipped and counted.
- A point is already on the map, and skipped, when its `id` matches, or the same bird is within ~10 m on the same day.
- Imported pins are marked `source: import`. The life list is left alone unless the person turns on
  "Add to my life list too" (off by default, for a friend's map). The free 10-bird limit applies.
