#include <windows.h>  // <-- This must be the first Windows header
#include <winrt/Windows.Data.Xml.Dom.h>
#include <winrt/Windows.Foundation.Collections.h>

#include <exception>
#include <vector>

#include "ffi_api.h"
#include "plugin.hpp"
#include "utils.hpp"

using winrt::Windows::Data::Xml::Dom::XmlDocument;

bool hasPackageIdentity() {
  try {
    if (!IsWindows8OrGreater()) return false;
    uint32_t length = 0;
    int error = GetCurrentPackageFullName(&length, nullptr);
    return error != APPMODEL_ERROR_NO_PACKAGE;
  } catch (...) {
    return false;
  }
}

NativePlugin* createPlugin() {
  try {
    return new NativePlugin();
  } catch (...) {
    return nullptr;
  }
}

void disposePlugin(NativePlugin* plugin) {
  try {
    delete plugin;
  } catch (...) {
  }
}

bool init(
  NativePlugin* plugin, char* appName, char* aumId, char* guid, char* iconPath,
  NativeNotificationCallback callback
) {
  if (plugin == nullptr || appName == nullptr || aumId == nullptr || guid == nullptr) {
    return false;
  }
  try {
    plugin->isReady = false;
    optional<string> icon;
    if (iconPath != nullptr && iconPath[0] != '\0') {
      icon = string(iconPath);
    }
    const auto didRegister = plugin->registerApp(aumId, appName, guid, icon, callback);
    if (!didRegister) return false;
    plugin->hasIdentity = hasPackageIdentity();
    plugin->aumid = winrt::to_hstring(aumId);
    plugin->notifier = plugin->hasIdentity
      ? ToastNotificationManager::CreateToastNotifier()
      : ToastNotificationManager::CreateToastNotifier(plugin->aumid);
    plugin->history = ToastNotificationManager::History();
    plugin->isReady = true;
    return true;
  } catch (...) {
    plugin->isReady = false;
    return false;
  }
}

bool isValidXml(char* xml) {
  if (xml == nullptr) return false;
  try {
    XmlDocument doc = XmlDocument();
    doc.LoadXml(winrt::to_hstring(xml));
    return true;
  } catch (...) {
    return false;
  }
}

bool showNotification(NativePlugin* plugin, int id, char* xml, NativeStringMap bindings) {
  if (plugin == nullptr || !plugin->isReady || xml == nullptr) return false;
  try {
    XmlDocument doc;
    doc.LoadXml(winrt::to_hstring(xml));
    ToastNotification notification(doc);
    const auto data = dataFromMap(bindings);
    notification.Tag(winrt::to_hstring(id));
    notification.Data(data);
    plugin->notifier.value().Show(notification);
    return true;
  } catch (...) {
    return false;
  }
}

bool scheduleNotification(NativePlugin* plugin, int id, char* xml, int time) {
  if (plugin == nullptr || !plugin->isReady || xml == nullptr) return false;
  try {
    XmlDocument doc;
    doc.LoadXml(winrt::to_hstring(xml));
    ScheduledToastNotification notification(doc, winrt::clock::from_time_t(time));
    notification.Tag(winrt::to_hstring(id));
    plugin->notifier.value().AddToSchedule(notification);
    return true;
  } catch (...) {
    return false;
  }
}

NativeUpdateResult updateNotification(NativePlugin* plugin, int id, NativeStringMap bindings) {
  if (plugin == nullptr || !plugin->isReady) return NativeUpdateResult::failed;
  try {
    const auto tag = winrt::to_hstring(id);
    const auto data = dataFromMap(bindings);
    const auto result = plugin->notifier.value().Update(data, tag);
    return (NativeUpdateResult) result;
  } catch (...) {
    return NativeUpdateResult::failed;
  }
}

void cancelAll(NativePlugin* plugin) {
  if (plugin == nullptr || !plugin->isReady) return;
  try {
    if (plugin->hasIdentity) {
      plugin->history.value().Clear();
    } else {
      plugin->history.value().Clear(plugin->aumid);
    }
    for (const auto notification : plugin->notifier.value().GetScheduledToastNotifications()) {
      plugin->notifier.value().RemoveFromSchedule(notification);
    }
  } catch (...) {
  }
}

void cancelNotification(NativePlugin* plugin, int id) {
  if (plugin == nullptr || !plugin->isReady) return;
  try {
    const auto tag = winrt::to_hstring(id);
    if (plugin->hasIdentity) plugin->history.value().Remove(tag);
    for (const auto notification : plugin->notifier.value().GetScheduledToastNotifications()) {
      if (notification.Tag() == tag) {
        plugin->notifier.value().RemoveFromSchedule(notification);
        return;
      }
    }
  } catch (...) {
  }
}

NativeNotificationDetails* getActiveNotifications(NativePlugin* plugin, int* size) {
  if (size == nullptr) return nullptr;
  *size = 0;
  if (plugin == nullptr || !plugin->isReady || !plugin->hasIdentity) {
    return nullptr;
  }
  try {
    const auto active = plugin->history.value().GetHistory();
    std::vector<int> ids;
    ids.reserve(active.Size());
    for (const auto notification : active) {
      try {
        const auto tagStr = winrt::to_string(notification.Tag());
        ids.push_back(std::stoi(tagStr));
      } catch (...) {
      }
    }
    *size = static_cast<int>(ids.size());
    if (ids.empty()) return nullptr;
    const auto result = new NativeNotificationDetails[ids.size()];
    for (size_t i = 0; i < ids.size(); ++i) {
      result[i].id = ids[i];
    }
    return result;
  } catch (...) {
    *size = 0;
    return nullptr;
  }
}

NativeNotificationDetails* getPendingNotifications(NativePlugin* plugin, int* size) {
  if (size == nullptr) return nullptr;
  *size = 0;
  if (plugin == nullptr || !plugin->isReady) {
    return nullptr;
  }
  try {
    const auto pending = plugin->notifier.value().GetScheduledToastNotifications();
    std::vector<int> ids;
    ids.reserve(pending.Size());
    for (const auto notification : pending) {
      try {
        const auto tagStr = winrt::to_string(notification.Tag());
        ids.push_back(std::stoi(tagStr));
      } catch (...) {
      }
    }
    *size = static_cast<int>(ids.size());
    if (ids.empty()) return nullptr;
    const auto result = new NativeNotificationDetails[ids.size()];
    for (size_t i = 0; i < ids.size(); ++i) {
      result[i].id = ids[i];
    }
    return result;
  } catch (...) {
    *size = 0;
    return nullptr;
  }
}

void freeDetailsArray(NativeNotificationDetails* ptr) {
  try {
    delete[] ptr;
  } catch (...) {
  }
}

void freeLaunchDetails(NativeLaunchDetails details) {
  try {
    if (details.payload != nullptr) delete[] details.payload;
    for (int index = 0; index < details.data.size; index++) {
      const auto pair = details.data.entries[index];
      delete pair.key;
      delete pair.value;
    }
    if (details.data.entries != nullptr) delete[] details.data.entries;
  } catch (...) {
  }
}
