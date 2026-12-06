// Copyright 2025 The Helium Authors
// You can use, redistribute, and/or modify this source code under
// the terms of the GPL-3.0 license that can be found in the LICENSE file.

import '../controls/settings_dropdown_menu.js';
import '../controls/settings_toggle_button.js';
import '../settings_page/settings_section.js';

import {WebUiListenerMixin} from '/shared/settings/web_ui_listener_mixin.js';
import {PolymerElement} from 'chrome://resources/polymer/v3_0/polymer/polymer_bundled.min.js';

import type {DropdownMenuOptionList} from '../controls/settings_dropdown_menu.js';
// <if expr="is_macosx">
import type {SettingsToggleButtonElement} from '../controls/settings_toggle_button.js';
// </if>
import {loadTimeData} from '../i18n_setup.js';
// <if expr="is_macosx">
import {AppearanceBrowserProxyImpl} from './appearance_browser_proxy.js';
// </if>
import {getTemplate} from './appearance_behavior_page.html.js';

const AppearanceBehaviorPageElementBase = WebUiListenerMixin(PolymerElement);

export class AppearanceBehaviorPageElement extends
    AppearanceBehaviorPageElementBase {
  static get is() {
    return 'settings-appearance-behavior-page';
  }

  static get template() {
    return getTemplate();
  }

  static get properties() {
    return {
      autoArchiveTabsOptions_: {
        readOnly: true,
        type: Array,
        value() {
          return [
            {value: 0, name: loadTimeData.getString('autoArchiveTabsNever')},
            {value: 1, name: loadTimeData.getString('autoArchiveTabs1Day')},
            {value: 3, name: loadTimeData.getString('autoArchiveTabs3Days')},
            {value: 7, name: loadTimeData.getString('autoArchiveTabs7Days')},
            {value: 14, name: loadTimeData.getString('autoArchiveTabs14Days')},
            {value: 30, name: loadTimeData.getString('autoArchiveTabs30Days')},
          ];
        },
      },
      // <if expr="is_macosx">
      opensExternalLinksPref_: Object,
      // </if>
    };
  }

  declare private autoArchiveTabsOptions_: DropdownMenuOptionList;
  // <if expr="is_macosx">
  declare private opensExternalLinksPref_:
      chrome.settingsPrivate.PrefObject<boolean>;

  override ready() {
    super.ready();
    this.setOpensExternalLinks_(false);
    AppearanceBrowserProxyImpl.getInstance().getOpensExternalLinks().then(
        opens => this.setOpensExternalLinks_(opens));
    this.addWebUiListener(
        'opens-external-links-changed',
        (opens: boolean) => this.setOpensExternalLinks_(opens));
  }

  private setOpensExternalLinks_(opens: boolean) {
    this.opensExternalLinksPref_ = {
      key: '',
      type: chrome.settingsPrivate.PrefType.BOOLEAN,
      value: opens,
    };
  }

  private onOpensExternalLinksChange_(event: Event) {
    const toggle = event.target as SettingsToggleButtonElement;
    AppearanceBrowserProxyImpl.getInstance().setOpensExternalLinks(
        toggle.checked);
  }
  // </if>
}

declare global {
  interface HTMLElementTagNameMap {
    'settings-appearance-behavior-page': AppearanceBehaviorPageElement;
  }
}

customElements.define(AppearanceBehaviorPageElement.is, AppearanceBehaviorPageElement);
