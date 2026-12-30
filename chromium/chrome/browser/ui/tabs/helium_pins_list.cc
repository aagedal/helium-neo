// Copyright 2026 The Helium Authors
// You can use, redistribute, and/or modify this source code under
// the terms of the GPL-3.0 license that can be found in the LICENSE file.

#include "chrome/browser/ui/tabs/helium_pins_list.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <optional>
#include <utility>

#include "base/uuid.h"
#include "components/split_tabs/split_layout_tree.h"

namespace helium_pins {

namespace {

// Keys of the pinned tabs preference entries. "url" is shared with
// PinnedTabCodec, which still reads the list to open pins at startup.
constexpr char kUrlKey[] = "url";
constexpr char kIdKey[] = "id";
constexpr char kSplitKey[] = "split";
constexpr char kSplitLayoutKey[] = "split_layout";
constexpr char kSplitRatioKey[] = "split_ratio";
constexpr char kStackedLayout[] = "stacked";
// Shared with PinnedTabCodec, which opens pins at startup in their container.
constexpr char kContainerIdKey[] = "container_id";
// Neo saves the whole layout of splits with more than two panes, and the
// settings of each pane.
constexpr char kSplitTreeKey[] = "split_tree";
constexpr char kPaneSettingsKey[] = "pane_settings";
constexpr char kSpaceIdKey[] = "space_id";
constexpr char kAllSpacesKey[] = "all_spaces";
constexpr char kSpaceContainerIdKey[] = "space_container_id";

std::map<std::string, std::string> ReadPaneSettings(
    const base::DictValue& dict) {
  std::map<std::string, std::string> settings;
  if (const base::DictValue* const values = dict.FindDict(kPaneSettingsKey)) {
    for (const auto [key, value] : *values) {
      if (value.is_string()) {
        settings[key] = value.GetString();
      }
    }
  }

  return settings;
}

}  // namespace

std::string CreatePinId() {
  return base::Uuid::GenerateRandomV4().AsLowercaseString();
}

std::optional<LegacySplit> ReadLegacySplit(const base::DictValue& entry) {
  const base::DictValue* const split = entry.FindDict(kSplitKey);
  if (!split) {
    return std::nullopt;
  }

  const std::string* const id = split->FindString("id");
  const std::optional<int> layout = split->FindInt("layout");
  const std::optional<int> arrangement = split->FindInt("arrangement");
  const std::optional<double> ratio = split->FindDouble("ratio");
  const base::ListValue* const weights = split->FindList("weights");
  if (!id || id->empty() || !layout || *layout < 0 || *layout > 1 ||
      !arrangement || *arrangement < 0 || *arrangement > 4 || !ratio ||
      !std::isfinite(*ratio) || *ratio <= 0 || *ratio >= 1 || !weights ||
      weights->size() != split_tabs::kLegacySplitPaneWeights) {
    return std::nullopt;
  }

  std::array<double, split_tabs::kLegacySplitPaneWeights> sizes;
  for (size_t i = 0; i < sizes.size(); ++i) {
    if (!(*weights)[i].is_double() && !(*weights)[i].is_int()) {
      return std::nullopt;
    }
    sizes[i] = (*weights)[i].GetDouble();
    if (!std::isfinite(sizes[i]) || sizes[i] < 0.001 || sizes[i] > 1000) {
      return std::nullopt;
    }
  }

  LegacySplit result{
      *id, split_tabs::SplitTabVisualData::FromArrangement(
               static_cast<split_tabs::SplitTabLayout>(*layout), *ratio,
               static_cast<split_tabs::SplitTabArrangement>(*arrangement),
               sizes)};
  // Newer versions also save the layout tree, which replaces the arrangement.
  if (const std::string* const tree = split->FindString("tree")) {
    if (std::optional<split_tabs::SplitLayoutTree> parsed =
            split_tabs::SplitLayoutTree::Parse(*tree,
                                               split_tabs::kMaxSplitPanes)) {
      result.visual_data.set_tree(std::move(*parsed));
    }
  }

  return result;
}

PinList::PinList() = default;
PinList::PinList(const PinList&) = default;
PinList& PinList::operator=(const PinList&) = default;
PinList::PinList(PinList&&) = default;
PinList& PinList::operator=(PinList&&) = default;
PinList::~PinList() = default;

// static
PinList PinList::FromPref(const base::ListValue& value) {
  PinList list;
  // The id that PinnedTabCodec gave the split of the last migrated pin.
  std::string legacy_split;
  for (const base::Value& entry : value) {
    const base::DictValue* const dict = entry.GetIfDict();
    const std::string* const url = dict ? dict->FindString(kUrlKey) : nullptr;
    if (!url) {
      legacy_split.clear();
      continue;
    }

    const GURL pin_url(*url);
    if (!pin_url.is_valid()) {
      legacy_split.clear();
      continue;
    }

    const std::string* const id = dict->FindString(kIdKey);
    if (id && !id->empty() && list.Find(*id) == list.end()) {
      legacy_split.clear();
      list.pins_.push_back({*id, pin_url});
      if (const std::string* const container_id =
              dict->FindString(kContainerIdKey)) {
        list.pins_.back().container_id = *container_id;
      }

      if (const std::string* const split = dict->FindString(kSplitKey)) {
        Pin& pin = list.pins_.back();
        pin.split = *split;
        const std::string* const layout = dict->FindString(kSplitLayoutKey);
        pin.split_visual_data = split_tabs::SplitTabVisualData(
            layout && *layout == kStackedLayout
                ? split_tabs::SplitTabLayout::kStacked
                : split_tabs::SplitTabLayout::kSideBySide,
            dict->FindDouble(kSplitRatioKey).value_or(0.5));
        if (const std::string* const tree = dict->FindString(kSplitTreeKey)) {
          if (std::optional<split_tabs::SplitLayoutTree> parsed =
                  split_tabs::SplitLayoutTree::Parse(
                      *tree, split_tabs::kMaxSplitPanes)) {
            pin.split_visual_data.set_tree(std::move(*parsed));
          }
        }
      }

      list.pins_.back().pane_settings = ReadPaneSettings(*dict);
      if (const std::string* const space_id = dict->FindString(kSpaceIdKey)) {
        list.pins_.back().space_id = *space_id;
      }
      list.pins_.back().all_spaces =
          dict->FindBool(kAllSpacesKey).value_or(false);
      if (const std::string* const space_container_id =
              dict->FindString(kSpaceContainerIdKey)) {
        list.pins_.back().space_container_id = *space_container_id;
      }
      continue;
    }

    // Lists written by PinnedTabCodec have no ids and repeat a URL for every
    // window that pinned it, so all windows' pins are merged into one set.
    // Read the legacy split before deduplicating URLs so multi-pane splits
    // containing the same URL (e.g. Desktop+Mobile previews or multiple NTPs)
    // keep all panes instead of dissolving.
    std::optional<LegacySplit> split = ReadLegacySplit(*dict);
    const bool continues_split = split && split->id == legacy_split;
    if (!continues_split &&
        std::ranges::contains(list.pins_, pin_url, &Pin::url)) {
      legacy_split.clear();
      continue;
    }

    const std::string new_id = CreatePinId();
    list.pins_.push_back({new_id, pin_url});
    list.pins_.back().pane_settings = ReadPaneSettings(*dict);
    list.migrated_ids_.insert(new_id);

    // Neo saved each pane of a pinned split with the split's id and layout.
    // The panes of a split follow each other, so consecutive pins of the same
    // split become one split, named after its first pin.
    if (!split) {
      legacy_split.clear();
      continue;
    }

    Pin& pin = list.pins_.back();
    if (continues_split) {
      const Pin& previous = list.pins_[list.pins_.size() - 2];
      pin.split = previous.split;
      pin.split_visual_data = previous.split_visual_data;
    } else {
      pin.split = new_id;
      pin.split_visual_data = std::move(split->visual_data);
      legacy_split = std::move(split->id);
    }
  }

  // A split needs two panes. Others were pinned in other windows, whose
  // repeated pins were merged above.
  std::map<std::string, size_t> split_sizes;
  for (const Pin& pin : list.pins_) {
    if (!pin.split.empty()) {
      ++split_sizes[pin.split];
    }
  }
  for (Pin& pin : list.pins_) {
    if (!pin.split.empty() && split_sizes[pin.split] < 2) {
      pin.split.clear();
      pin.split_visual_data = split_tabs::SplitTabVisualData();
    }
  }

  return list;
}

base::ListValue PinList::ToPref() const {
  base::ListValue value;
  for (const Pin& pin : pins_) {
    base::DictValue entry =
        base::DictValue().Set(kUrlKey, pin.url.spec()).Set(kIdKey, pin.id);
    if (!pin.container_id.empty()) {
      entry.Set(kContainerIdKey, pin.container_id);
    }

    if (!pin.split.empty()) {
      entry.Set(kSplitKey, pin.split);
      if (pin.split_visual_data.split_layout() ==
          split_tabs::SplitTabLayout::kStacked) {
        entry.Set(kSplitLayoutKey, kStackedLayout);
      }

      entry.Set(kSplitRatioKey, pin.split_visual_data.split_ratio());
      if (const std::string tree = pin.split_visual_data.SerializedTree();
          !tree.empty()) {
        entry.Set(kSplitTreeKey, tree);
      }
    }

    if (!pin.pane_settings.empty()) {
      base::DictValue settings;
      for (const auto& [key, setting_value] : pin.pane_settings) {
        settings.Set(key, setting_value);
      }
      entry.Set(kPaneSettingsKey, std::move(settings));
    }

    if (!pin.space_id.empty()) {
      entry.Set(kSpaceIdKey, pin.space_id);
    }
    if (pin.all_spaces) {
      entry.Set(kAllSpacesKey, true);
    }
    if (!pin.space_container_id.empty()) {
      entry.Set(kSpaceContainerIdKey, pin.space_container_id);
    }

    value.Append(std::move(entry));
  }

  return value;
}

PinList::iterator PinList::Find(const std::string& id) {
  return std::ranges::find(pins_, id, &Pin::id);
}

PinList::const_iterator PinList::Find(const std::string& id) const {
  return std::ranges::find(pins_, id, &Pin::id);
}

bool PinList::StablePartitionGlobalFirst() {
  std::vector<Pin> partitioned;
  partitioned.reserve(pins_.size());
  for (const Pin& pin : pins_) {
    if (pin.all_spaces) {
      partitioned.push_back(pin);
    }
  }
  for (const Pin& pin : pins_) {
    if (!pin.all_spaces) {
      partitioned.push_back(pin);
    }
  }
  bool changed = false;
  for (size_t i = 0; i < pins_.size(); ++i) {
    if (pins_[i].id != partitioned[i].id) {
      changed = true;
      break;
    }
  }
  if (changed) {
    pins_ = std::move(partitioned);
  }
  return changed;
}

PinList::iterator PinList::insert(const_iterator position, Pin pin) {
  return pins_.insert(position, std::move(pin));
}

PinList::iterator PinList::erase(const_iterator position) {
  return pins_.erase(position);
}

}  // namespace helium_pins
