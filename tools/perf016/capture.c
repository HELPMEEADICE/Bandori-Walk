/* Opt-in test-only GDExtension. Loaded after settling, never included in a release. */
#include "gdextension_interface.h"
#include <windows.h>
#include "renderdoc_app.h"
static void noop(void *data, GDExtensionInitializationLevel level) {}
__declspec(dllexport) GDExtensionBool capture_init(GDExtensionInterfaceGetProcAddress api,
        GDExtensionClassLibraryPtr library, GDExtensionInitialization *init) {
    HMODULE module = GetModuleHandleW(L"renderdoc.dll");
    if (!module) return 0;
    pRENDERDOC_GetAPI get = (pRENDERDOC_GetAPI)GetProcAddress(module, "RENDERDOC_GetAPI");
    RENDERDOC_API_1_4_0 *doc = NULL;
    if (!get || get(eRENDERDOC_API_Version_1_4_0, (void **)&doc) != 1) return 0;
    doc->SetCaptureFilePathTemplate(".work/p16/gate");
    doc->TriggerCapture();
    init->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
    init->initialize = noop;
    init->deinitialize = noop;
    return 1;
}
