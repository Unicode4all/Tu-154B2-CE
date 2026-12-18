#include "t154_gis_native/gdal_loader.h"

#include "t154_gis_native/geometry_utils.h"
#include "t154_gis_native/geos_utils.h"
#include "t154_gis_native/registry.h"

#include <memory>
#include <mutex>
#include <string>
#include <utility>
#include <vector>

#include <ogrsf_frmts.h>

namespace t154_gis_native
{
namespace
{
std::once_flag gdal_registration_once;
}

void ensure_gdal_registered()
{
    std::call_once(gdal_registration_once, []() {
        GDALAllRegister();
    });
}

Properties read_properties(OGRFeature* feature)
{
    Properties props;
    if (!feature) return props;
    const OGRFeatureDefn* defn = feature->GetDefnRef();
    if (!defn) return props;
    const int count = feature->GetFieldCount();
    for (int i = 0; i < count; ++i)
    {
        if (!feature->IsFieldSetAndNotNull(i)) continue;
        const OGRFieldDefn* field = defn->GetFieldDefn(i);
        if (!field) continue;
        const char* name = field->GetNameRef();
        const char* value = feature->GetFieldAsString(i);
        if (name && value) props.values[name] = value;
    }
    return props;
}

std::vector<Coord> ring_to_coords(const OGRLinearRing* ring)
{
    std::vector<Coord> coords;
    if (!ring) return coords;
    const int count = ring->getNumPoints();
    coords.reserve(static_cast<std::size_t>(count));
    for (int i = 0; i < count; ++i) coords.push_back({ ring->getX(i), ring->getY(i) });
    return sanitize_ring(coords);
}

void append_polygon_segment(LodLevel& lod, const OGRPolygon* polygon, const Properties& props)
{
    if (!polygon) return;
    std::vector<Coord> outer = ring_to_coords(polygon->getExteriorRing());
    if (outer.size() < 3) return;

    Segment segment;
    segment.is_polygon = true;
    segment.properties = props;
    segment.coords = outer;
    segment.outlines = extract_boundary_outlines_geos(polygon);
    if (segment.outlines.empty()) segment.outlines.push_back(outer);
    segment.polygon_wkb = export_wkb(polygon);
    segment.bbox = compute_bbox(segment.outlines);
    lod.segments.push_back(std::move(segment));
}

void append_line_segment(CanonicalLayerData& data, const OGRLineString* line, const Properties& props)
{
    if (!line || line->getNumPoints() < 2) return;
    Segment segment;
    segment.properties = props;
    segment.coords.reserve(static_cast<std::size_t>(line->getNumPoints()));
    for (int i = 0; i < line->getNumPoints(); ++i) segment.coords.push_back({ line->getX(i), line->getY(i) });
    segment.coords = sanitize_ring(segment.coords);
    if (segment.coords.size() < 2) return;
    segment.bbox = compute_bbox(segment.coords);
    data.line_segments.push_back(std::move(segment));
}

void append_point_feature(CanonicalLayerData& data, const OGRPoint* point, const Properties& props)
{
    if (!point) return;
    data.points.push_back({ point->getX(), point->getY(), props });
}

void collect_polygon_features(CanonicalLayerData& data, const OGRGeometry* geometry, const Properties& props)
{
    if (!geometry) return;
    const OGRwkbGeometryType type = wkbFlatten(geometry->getGeometryType());
    switch (type)
    {
    case wkbPolygon:
    {
        std::vector<unsigned char> wkb = export_wkb(geometry);
        if (!wkb.empty()) data.polygons.push_back({ std::move(wkb), props });
        break;
    }
    case wkbMultiPolygon:
    case wkbGeometryCollection:
    {
        const auto* collection = geometry->toGeometryCollection();
        for (int i = 0; collection && i < collection->getNumGeometries(); ++i)
            collect_polygon_features(data, collection->getGeometryRef(i), props);
        break;
    }
    default:
        break;
    }
}

void ingest_canonical_geometry(CanonicalLayerData& data, const OGRGeometry* geometry, const Properties& props)
{
    if (!geometry) return;

    const OGRwkbGeometryType flat_type = wkbFlatten(geometry->getGeometryType());
    switch (flat_type)
    {
    case wkbPoint:
        append_point_feature(data, geometry->toPoint(), props);
        return;
    case wkbLineString:
        append_line_segment(data, geometry->toLineString(), props);
        return;
    case wkbMultiPoint:
    case wkbMultiLineString:
    case wkbGeometryCollection:
    {
        const auto* collection = geometry->toGeometryCollection();
        for (int i = 0; collection && i < collection->getNumGeometries(); ++i)
            ingest_canonical_geometry(data, collection->getGeometryRef(i), props);
        return;
    }
    default:
        break;
    }

    if (!is_polygonal_type(flat_type)) return;

    auto valid_geometry = clone_valid_geometry(const_cast<OGRGeometry*>(geometry), 0.0);
    if (!valid_geometry) return;
    collect_polygon_features(data, valid_geometry.get(), props);
}

void append_polygon_geometry_to_lod(LodLevel& lod, const OGRGeometry* geometry, const Properties& props)
{
    if (!geometry) return;

    const OGRwkbGeometryType type = wkbFlatten(geometry->getGeometryType());
    switch (type)
    {
    case wkbPolygon:
        append_polygon_segment(lod, geometry->toPolygon(), props);
        break;
    case wkbMultiPolygon:
    case wkbGeometryCollection:
    {
        const auto* collection = geometry->toGeometryCollection();
        for (int i = 0; collection && i < collection->getNumGeometries(); ++i)
            append_polygon_geometry_to_lod(lod, collection->getGeometryRef(i), props);
        break;
    }
    default:
        break;
    }
}

LodLevel build_lod_level(const CanonicalLayerData& canonical, double min_range_km, double simplify_epsilon, bool shared_lines)
{
    LodLevel lod;
    lod.min_range_km = min_range_km;
    lod.points = canonical.points;
    lod.segments = canonical.line_segments;

    for (const auto& polygon : canonical.polygons)
    {
        auto geometry = import_wkb_geometry(polygon.geometry_wkb);
        if (!geometry) continue;

        if (simplify_epsilon > 0.0)
        {
            OGRGeometry* simplified = geometry->SimplifyPreserveTopology(simplify_epsilon);
            geometry.reset(simplified);
            if (!geometry) continue;
        }

        append_polygon_geometry_to_lod(lod, geometry.get(), polygon.properties);
    }

    if (shared_lines && !canonical.polygons.empty()) append_coverage_boundaries_geos(lod);
    return lod;
}

std::unique_ptr<Layer> load_layer_impl(const char* path, const char* object_name, bool shared_lines, bool use_lod)
{
    const std::string requested_object = object_name ? object_name : "";
    ensure_gdal_registered();
    GDALDataset* raw_ds = static_cast<GDALDataset*>(GDALOpenEx(path, GDAL_OF_VECTOR | GDAL_OF_READONLY, nullptr, nullptr, nullptr));
    if (!raw_ds)
    {
        last_error() = std::string("GDALOpenEx failed for ") + (path ? path : "");
        return nullptr;
    }
    std::unique_ptr<GDALDataset, void (*)(GDALDataset*)> dataset(raw_ds, [](GDALDataset* ds) {
        GDALClose(static_cast<GDALDatasetH>(ds));
    });

    CanonicalLayerData canonical;
    for (int layer_idx = 0; layer_idx < dataset->GetLayerCount(); ++layer_idx)
    {
        OGRLayer* ogr_layer = dataset->GetLayer(layer_idx);
        if (!ogr_layer) continue;
        if (!requested_object.empty())
        {
            const char* layer_name = ogr_layer->GetName();
            if (!layer_name || requested_object != layer_name) continue;
        }
        ogr_layer->ResetReading();
        while (OGRFeature* feature = ogr_layer->GetNextFeature())
        {
            std::unique_ptr<OGRFeature, void (*)(OGRFeature*)> feature_ptr(feature, OGRFeature::DestroyFeature);
            Properties props = read_properties(feature);
            ingest_canonical_geometry(canonical, feature->GetGeometryRef(), props);
        }
    }

    const bool build_polygon_lods = use_lod && !canonical.polygons.empty();
    const std::vector<std::pair<double, double>> lod_specs = build_polygon_lods
        ? std::vector<std::pair<double, double>> { {10000, 0.5}, {5000, 0.2}, {1000, 0.05}, {500, 0.01}, {0, 0} }
        : std::vector<std::pair<double, double>> { {0, 0} };

    auto layer = std::make_unique<Layer>();
    layer->lods.reserve(lod_specs.size());
    for (const auto& spec : lod_specs)
        layer->lods.push_back(build_lod_level(canonical, spec.first, spec.second, shared_lines));

    return layer;
}

int select_lod(const Layer& layer, double range_km)
{
    if (layer.lods.empty()) return -1;
    for (std::size_t i = 0; i < layer.lods.size(); ++i)
    {
        if (range_km >= layer.lods[i].min_range_km) return static_cast<int>(i) + 1;
    }
    return static_cast<int>(layer.lods.size());
}

}
