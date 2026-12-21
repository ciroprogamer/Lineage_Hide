#include "feature_filter.h"

// Every feature declared by vendor/lineage/config/permissions uses this
// prefix.  Matching the prefix instead of a fixed list also covers names added
// by later releases (org.lineageos.accessories appeared in LineageOS 24).
bool hide_feature(std::string_view feature_name) {
    return feature_name.starts_with("org.lineageos.");
}
