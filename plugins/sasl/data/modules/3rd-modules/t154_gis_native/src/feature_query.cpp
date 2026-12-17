#include "t154_gis_native/gdal_loader.h"
#include "t154_gis_native/registry.h"

#include <memory>
#include <set>
#include <string>
#include <vector>

#include <ogrsf_frmts.h>

// Raw feature queries for consumers that project geometry themselves (the PA-3 chart):
// no validity repair, LOD or projection, just the features intersecting a lon/lat rectangle.

namespace t154_gis_native
{
namespace
{
struct Rect
{
    double min_lon, min_lat, max_lon, max_lat;
};

// A rectangle reaching past ±180° longitude becomes two
std::vector<Rect> wrap_rects(const BBox& b)
{
    std::vector<Rect> rects;
    if (b.max_lon - b.min_lon >= 360.0)
    {
        rects.push_back({ -180.0, b.min_lat, 180.0, b.max_lat });
    }
    else if (b.min_lon < -180.0)
    {
        rects.push_back({ b.min_lon + 360.0, b.min_lat, 180.0, b.max_lat });
        rects.push_back({ -180.0, b.min_lat, b.max_lon, b.max_lat });
    }
    else if (b.max_lon > 180.0)
    {
        rects.push_back({ b.min_lon, b.min_lat, 180.0, b.max_lat });
        rects.push_back({ -180.0, b.min_lat, b.max_lon - 360.0, b.max_lat });
    }
    else
    {
        rects.push_back({ b.min_lon, b.min_lat, b.max_lon, b.max_lat });
    }
    return rects;
}

Properties pick_properties(OGRFeature* feature, const std::vector<std::string>& fields)
{
    if (fields.empty()) return read_properties(feature);
    Properties props;
    for (const auto& name : fields)
    {
        const int idx = feature->GetFieldIndex(name.c_str());
        if (idx < 0 || !feature->IsFieldSetAndNotNull(idx)) continue;
        const char* value = feature->GetFieldAsString(idx);
        if (value) props.values[name] = value;
    }
    return props;
}

void append_points(FeatureSet& set, const OGRSimpleCurve* curve)
{
    const int count = curve->getNumPoints();
    set.parts.push_back({ static_cast<int>(set.coords.size() / 2), count });
    for (int i = 0; i < count; ++i)
    {
        set.coords.push_back(curve->getX(i));
        set.coords.push_back(curve->getY(i));
    }
}

void begin_feature(FeatureSet& set, int kind, const Properties& props)
{
    set.features.push_back({ kind, static_cast<int>(set.parts.size()), 0 });
    set.properties.push_back(props);
}

void append_geometry(FeatureSet& set, const OGRGeometry* geometry, const Properties& props)
{
    if (!geometry) return;
    switch (wkbFlatten(geometry->getGeometryType()))
    {
    case wkbPoint:
    {
        const OGRPoint* point = geometry->toPoint();
        if (point->IsEmpty()) return;
        begin_feature(set, T154_GIS_FEATURE_POINT, props);
        set.parts.push_back({ static_cast<int>(set.coords.size() / 2), 1 });
        set.coords.push_back(point->getX());
        set.coords.push_back(point->getY());
        set.features.back().part_count = 1;
        return;
    }
    case wkbLineString:
    {
        const OGRLineString* line = geometry->toLineString();
        if (line->getNumPoints() < 2) return;
        begin_feature(set, T154_GIS_FEATURE_LINE, props);
        append_points(set, line);
        set.features.back().part_count = 1;
        return;
    }
    case wkbPolygon:
    {
        const OGRPolygon* polygon = geometry->toPolygon();
        const OGRLinearRing* outer = polygon->getExteriorRing();
        if (!outer || outer->getNumPoints() < 4) return;
        begin_feature(set, T154_GIS_FEATURE_POLYGON, props);
        append_points(set, outer);
        int parts = 1;
        for (int i = 0; i < polygon->getNumInteriorRings(); ++i)
        {
            const OGRLinearRing* hole = polygon->getInteriorRing(i);
            if (!hole || hole->getNumPoints() < 4) continue;
            append_points(set, hole);
            ++parts;
        }
        set.features.back().part_count = parts;
        return;
    }
    case wkbMultiPoint:
    case wkbMultiLineString:
    case wkbMultiPolygon:
    case wkbGeometryCollection:
    {
        const auto* collection = geometry->toGeometryCollection();
        for (int i = 0; collection && i < collection->getNumGeometries(); ++i)
            append_geometry(set, collection->getGeometryRef(i), props);
        return;
    }
    default:
        return;
    }
}
}

std::unique_ptr<FeatureSet> query_features_impl(const char* path, const char* object_name, const BBox& bbox,
                                                const std::vector<std::string>& fields)
{
    const std::string requested_object = object_name ? object_name : "";
    ensure_gdal_registered();
    // Sources carry a .prj that GDAL tries to identify against proj.db, which is not shipped;
    // coordinates are used as lon/lat regardless, so keep that noise off the console
    struct QuietErrors
    {
        QuietErrors() { CPLPushErrorHandler(CPLQuietErrorHandler); }
        ~QuietErrors() { CPLPopErrorHandler(); }
    } quiet;
    GDALDataset* raw_ds = static_cast<GDALDataset*>(GDALOpenEx(path, GDAL_OF_VECTOR | GDAL_OF_READONLY, nullptr, nullptr, nullptr));
    if (!raw_ds)
    {
        last_error() = std::string("GDALOpenEx failed for ") + (path ? path : "");
        return nullptr;
    }
    std::unique_ptr<GDALDataset, void (*)(GDALDataset*)> dataset(raw_ds, [](GDALDataset* ds) {
        GDALClose(static_cast<GDALDatasetH>(ds));
    });

    auto set = std::make_unique<FeatureSet>();
    const std::vector<Rect> rects = wrap_rects(bbox);
    for (int layer_idx = 0; layer_idx < dataset->GetLayerCount(); ++layer_idx)
    {
        OGRLayer* ogr_layer = dataset->GetLayer(layer_idx);
        if (!ogr_layer) continue;
        if (!requested_object.empty())
        {
            const char* layer_name = ogr_layer->GetName();
            if (!layer_name || requested_object != layer_name) continue;
        }
        // A feature straddling both halves of a wrapped rectangle is read twice; keep one
        std::set<GIntBig> seen;
        for (const Rect& r : rects)
        {
            ogr_layer->SetSpatialFilterRect(r.min_lon, r.min_lat, r.max_lon, r.max_lat);
            ogr_layer->ResetReading();
            while (OGRFeature* feature = ogr_layer->GetNextFeature())
            {
                std::unique_ptr<OGRFeature, void (*)(OGRFeature*)> feature_ptr(feature, OGRFeature::DestroyFeature);
                if (rects.size() > 1 && !seen.insert(feature->GetFID()).second) continue;
                append_geometry(*set, feature->GetGeometryRef(), pick_properties(feature, fields));
            }
        }
        ogr_layer->SetSpatialFilter(nullptr);
    }
    return set;
}
}
