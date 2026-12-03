#!/usr/bin/env python3
# Copyright 2026 The Helium Authors
# You can use, redistribute, and/or modify this source code under
# the terms of the GPL-3.0 license that can be found in the LICENSE file.
"""Compile and exercise SplitLayoutTree with sanitizers without a Chromium build.

With --source-tree, compiles the patched Chromium sources directly. Otherwise,
reconstructs components/split_tabs/split_layout_tree.{h,cc} by applying the
relevant hunks from patches/series in order.
"""

import argparse
from pathlib import Path
import shutil
import subprocess
import tempfile

from third_party.unidiff import PatchSet

REPO = Path(__file__).resolve().parent.parent
TREE_HEADER = 'components/split_tabs/split_layout_tree.h'
TREE_SOURCE = 'components/split_tabs/split_layout_tree.cc'
TARGET_FILES = {TREE_HEADER, TREE_SOURCE}

HARNESS = r'''
#include "components/split_tabs/split_layout_tree.h"

#include <algorithm>
#include <cassert>
#include <cmath>
#include <iostream>
#include <optional>
#include <string>
#include <vector>

using namespace split_tabs;

namespace {

int Area(SplitRect r) {
  return r.width * r.height;
}

int Intersection(SplitRect a, SplitRect b) {
  return std::max(0, std::min(a.x + a.width, b.x + b.width) -
                         std::max(a.x, b.x)) *
         std::max(0, std::min(a.y + a.height, b.y + b.height) -
                         std::max(a.y, b.y));
}

void VerifyBounds(const SplitLayoutBounds& layout,
                  SplitRect container,
                  size_t expected_panes) {
  assert(layout.panes.size() == expected_panes);
  for (size_t i = 0; i < layout.panes.size(); ++i) {
    const auto p = layout.panes[i];
    assert(p.width >= 0 && p.height >= 0);
    assert(p.x >= container.x && p.y >= container.y);
    assert(p.x + p.width <= container.x + container.width);
    assert(p.y + p.height <= container.y + container.height);
    for (size_t j = 0; j < i; ++j) {
      assert(Intersection(p, layout.panes[j]) == 0);
    }
  }
  for (const auto& d : layout.dividers) {
    assert(d.bounds.width >= 0 && d.bounds.height >= 0);
    assert(d.bounds.x >= container.x && d.bounds.y >= container.y);
    assert(d.bounds.x + d.bounds.width <= container.x + container.width);
    assert(d.bounds.y + d.bounds.height <= container.y + container.height);
    for (const auto& p : layout.panes) {
      assert(Intersection(d.bounds, p) == 0);
    }
  }
}

}  // namespace

int main() {
  int geometry_cases = 0;

  // 1. Linear layouts from 2 to 16 panes across tiny and large containers.
  for (auto axis : {SplitAxis::kRow, SplitAxis::kColumn}) {
    for (size_t count = 2; count <= 16; ++count) {
      SplitLayoutTree tree = SplitLayoutTree::Linear(count, axis);
      assert(tree.pane_count() == count);
      assert(tree.axis() == axis);
      for (int width : {0, 1, 2, 7, 33, 200, 901}) {
        for (int height : {0, 1, 2, 7, 33, 200, 703}) {
          for (int divider_size : {0, 6}) {
            const SplitRect bounds{11, 23, width, height};
            const auto result = tree.Calculate(bounds, divider_size);
            VerifyBounds(result, bounds, count);
            assert(result.dividers.size() == count - 1);
            int total_area = 0;
            for (const auto& p : result.panes) {
              total_area += Area(p);
            }
            for (const auto& d : result.dividers) {
              total_area += Area(d.bounds);
            }
            assert(total_area == Area(bounds));
            ++geometry_cases;
          }
        }
      }
    }
  }

  // 2. Parse / Serialize round-trips and invalid inputs (including < 2 panes).
  assert(!SplitLayoutTree::Parse("", 16).has_value());
  assert(!SplitLayoutTree::Parse("P", 16).has_value());
  assert(!SplitLayoutTree::Parse("R(1:P)", 16).has_value());
  assert(!SplitLayoutTree::Parse("C(1:P)", 16).has_value());
  assert(!SplitLayoutTree::Parse("R(1:P,1:P)trailing", 16).has_value());
  assert(!SplitLayoutTree::Parse("R(0:P,1:P)", 16).has_value());
  assert(!SplitLayoutTree::Parse("R(-1:P,1:P)", 16).has_value());
  assert(!SplitLayoutTree::Parse("R(1:P,1:P,1:P)", 2).has_value());

  {
    auto parsed = SplitLayoutTree::Parse("R(1:P,2:C(1:P,1:P))", 16);
    assert(parsed.has_value());
    assert(parsed->pane_count() == 3);
    auto reparsed = SplitLayoutTree::Parse(parsed->Serialize(), 16);
    assert(reparsed.has_value());
    assert(reparsed->Serialize() == parsed->Serialize());
    assert(reparsed->HasSameShape(*parsed));
  }

  // 3. InsertPane, InsertPaneAtEdge, RemovePane, Transpose, Equalize*.
  {
    SplitLayoutTree tree;
    assert(tree.pane_count() == 2);
    assert(tree.InsertPane(1, SplitEdge::kBottom) == 2);
    assert(tree.pane_count() == 3);
    assert(tree.InsertPaneAtEdge(SplitEdge::kLeft, 0.25) == 0);
    assert(tree.pane_count() == 4);
    assert(tree.InsertPaneAtEdge(SplitEdge::kBottom, 0.0) == 4);
    assert(tree.pane_count() == 5);
    assert(tree.InsertPaneAtEdge(SplitEdge::kRight, 0.5) == 5);
    assert(tree.pane_count() == 6);

    const SplitRect box{0, 0, 1200, 800};
    auto before = tree.Calculate(box, 6);
    VerifyBounds(before, box, 6);

    // PaneBeside never returns self and finds valid neighbors.
    for (size_t pane = 0; pane < tree.pane_count(); ++pane) {
      for (auto edge :
           {SplitEdge::kLeft, SplitEdge::kRight, SplitEdge::kTop,
            SplitEdge::kBottom}) {
        auto neighbor = tree.PaneBeside(pane, edge);
        if (neighbor.has_value()) {
          assert(*neighbor != pane);
          assert(*neighbor < tree.pane_count());
        }
      }
    }

    tree.EqualizeAll();
    VerifyBounds(tree.Calculate(box, 6), box, 6);

    const std::string before_transpose = tree.Serialize();
    tree.Transpose();
    tree.Transpose();
    assert(tree.Serialize() == before_transpose);

    tree.RemovePane(0);
    assert(tree.pane_count() == 5);
    tree.SetPaneCount(16);
    assert(tree.pane_count() == 16);
    VerifyBounds(tree.Calculate(box, 6), box, 16);
    tree.SetPaneCount(2);
    assert(tree.pane_count() == 2);
  }

  // 4. ResizeDivider and ResizeDividerScalingSides invariants.
  int resize_cases = 0;
  for (size_t count : {2u, 3u, 4u, 6u, 8u}) {
    for (auto axis : {SplitAxis::kRow, SplitAxis::kColumn}) {
      const SplitRect box{10, 20, 1000, 1000};
      SplitLayoutTree base = SplitLayoutTree::Linear(count, axis);
      const auto initial = base.Calculate(box, 6);
      for (const auto& d : initial.dividers) {
        const int pair_total = d.first_size + d.second_size;
        const int all_total = d.before_size + d.after_size;
        for (int target : {-500, 0, 40, pair_total / 3, pair_total * 2 / 3,
                           pair_total + 500}) {
          SplitLayoutTree resized = base;
          resized.ResizeDivider(d.node, d.index, target, pair_total, 80);
          const auto after = resized.Calculate(box, 6);
          VerifyBounds(after, box, count);
          ++resize_cases;
        }
        for (int target : {-500, 0, 80, all_total / 3, all_total * 2 / 3,
                           all_total + 500}) {
          SplitLayoutTree scaled = base;
          scaled.ResizeDividerScalingSides(d.node, d.index, target, all_total,
                                           80);
          const auto after = scaled.Calculate(box, 6);
          VerifyBounds(after, box, count);
          ++resize_cases;
        }
        SplitLayoutTree eq = base;
        eq.EqualizeDivider(d.node, d.index);
        eq.EqualizeContainer(d.node);
        VerifyBounds(eq.Calculate(box, 6), box, count);
      }
    }
  }

  // 5. 2x2 grid neighbor navigation check.
  {
    auto grid = SplitLayoutTree::Parse("C(1:R(1:P,1:P),1:R(1:P,1:P))", 16);
    assert(grid.has_value());
    assert(grid->PaneBeside(0, SplitEdge::kRight) == 1);
    assert(grid->PaneBeside(0, SplitEdge::kBottom) == 2);
    assert(!grid->PaneBeside(0, SplitEdge::kLeft).has_value());
    assert(!grid->PaneBeside(0, SplitEdge::kTop).has_value());
    assert(grid->PaneBeside(3, SplitEdge::kLeft) == 2);
    assert(grid->PaneBeside(3, SplitEdge::kTop) == 1);
    assert(!grid->PaneBeside(3, SplitEdge::kRight).has_value());
    assert(!grid->PaneBeside(3, SplitEdge::kBottom).has_value());
  }

  std::cout << "PASS: " << geometry_cases << " tree geometry cases, "
            << resize_cases
            << " divider resize/scale cases, parse and navigation checks\n";
}
'''


def reconstruct_tree_sources(destination: Path) -> None:
    """Reconstruct split_layout_tree.{h,cc} from patches/series in order."""
    series = (REPO / 'patches/series').read_text().splitlines()
    for raw_line in series:
        line = raw_line.strip()
        if not line or line.startswith('#'):
            continue
        patch_path = REPO / 'patches' / line
        patch = PatchSet(patch_path.read_text())
        relevant = [pfile for pfile in patch if pfile.path in TARGET_FILES]
        if not relevant:
            continue
        diff_text = ''.join(str(pfile) for pfile in relevant)
        for pfile in relevant:
            if pfile.is_added_file:
                out_path = destination / pfile.path
                out_path.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run(
            ['patch', '-p1', '--fuzz=0', '-s'],
            input=diff_text,
            text=True,
            cwd=destination,
            check=True,
        )


def main():
    """Compile and run the SplitLayoutTree tests."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source-tree',
                        type=Path,
                        help='Chromium source tree with the Helium patches applied')
    parser.add_argument('--cxx', default='clang++')
    args = parser.parse_args()
    compiler = shutil.which(args.cxx)
    if not compiler:
        parser.error(f'C++ compiler not found: {args.cxx}')
    with tempfile.TemporaryDirectory(prefix='helium-split-tree-test-') as directory:
        temp = Path(directory)
        if args.source_tree:
            include_root = args.source_tree
            tree_cc = args.source_tree / TREE_SOURCE
        else:
            reconstruct_tree_sources(temp)
            include_root = temp
            tree_cc = temp / TREE_SOURCE
        test_cc = temp / 'test.cc'
        test_bin = temp / 'test'
        test_cc.write_text(HARNESS)
        subprocess.run([
            compiler, '-std=c++20', '-Wall', '-Wextra', '-Werror',
            '-fsanitize=address,undefined', '-I', str(include_root),
            str(tree_cc), str(test_cc), '-o', str(test_bin)
        ],
                       check=True)
        subprocess.run([str(test_bin)], check=True)


if __name__ == '__main__':
    main()
