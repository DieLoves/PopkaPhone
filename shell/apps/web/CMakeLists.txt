# naomi-web — «Браузер»: Naomi Web с НаомиОС (docs/WEB.md), отдельный процесс, клиент Wayland оболочки
# (запускает её оболочка: app_launcher). Движок — Qt WebEngine системы (Chromium 134); полосу рисует стол.
add_executable(naomi-web main.cpp web_bridge.cpp web_bridge.h web_store.cpp web_store.h web_filter.cpp web_filter.h
    ${CMAKE_SOURCE_DIR}/app/unix_signals.cpp ${CMAKE_SOURCE_DIR}/app/unix_signals.h)
# заголовков Qt WebEngine в среде сборки нет — связываем с библиотеками системы напрямую (main.cpp); три заголовка
# API перехватчика запросов — в third_party (README.md там)
target_include_directories(naomi-web PRIVATE ${CMAKE_SOURCE_DIR}/app ${CMAKE_CURRENT_SOURCE_DIR}/third_party)
find_library(QT_WEBENGINE_QUICK NAMES libQt6WebEngineQuick.so.6 REQUIRED)
find_library(QT_WEBENGINE_CORE NAMES libQt6WebEngineCore.so.6 REQUIRED)
target_link_libraries(naomi-web PRIVATE naomi-input Qt6::Gui Qt6::Qml Qt6::Quick Qt6::Network Qt6::Sql
    ${QT_WEBENGINE_QUICK} ${QT_WEBENGINE_CORE})

# поставщик EGL для libglvnd: libhybris, но ANGLE получает дисплей окна Qt — видеочип вместо llvmpipe
# (egl_vendor_hybris.c, docs/WEB.md «Видеочип на spes»); main.cpp подключает его json, если в системе есть libhybris.
# Заголовок libglvnd (glvnd/libeglabi.h) — из libglvnd-dev среды сборки; нет его (не телефон с libhybris) — не нужен
find_path(GLVND_EGL_ABI_DIR glvnd/libeglabi.h)
if(GLVND_EGL_ABI_DIR)
    add_library(naomi-egl-hybris MODULE egl_vendor_hybris.c)
    target_include_directories(naomi-egl-hybris PRIVATE ${GLVND_EGL_ABI_DIR})
    set_target_properties(naomi-egl-hybris PROPERTIES PREFIX "lib" C_VISIBILITY_PRESET hidden
        LIBRARY_OUTPUT_DIRECTORY ${CMAKE_CURRENT_BINARY_DIR})   # рядом с naomi-web
    target_link_libraries(naomi-egl-hybris PRIVATE ${CMAKE_DL_LIBS})
    file(GENERATE OUTPUT ${CMAKE_CURRENT_BINARY_DIR}/naomi-egl-hybris.json
        CONTENT "{\"file_format_version\": \"1.0.0\", \"ICD\": {\"library_path\": \"$<TARGET_FILE:naomi-egl-hybris>\"}}\n")
    add_dependencies(naomi-web naomi-egl-hybris)
endif()

add_custom_target(naomi-web-qml ALL
    COMMAND ${CMAKE_COMMAND} -E rm -rf $<TARGET_FILE_DIR:naomi-web>/qml
    COMMAND ${CMAKE_COMMAND} -E copy_directory ${CMAKE_CURRENT_SOURCE_DIR}/qml
            $<TARGET_FILE_DIR:naomi-web>/qml
    COMMAND ${CMAKE_COMMAND} -E rm -rf $<TARGET_FILE_DIR:naomi-web>/scripts
    COMMAND ${CMAKE_COMMAND} -E copy_directory ${CMAKE_CURRENT_SOURCE_DIR}/scripts
            $<TARGET_FILE_DIR:naomi-web>/scripts
    COMMAND ${CMAKE_COMMAND} -E rm -rf $<TARGET_FILE_DIR:naomi-web>/newtab
    COMMAND ${CMAKE_COMMAND} -E copy_directory ${CMAKE_CURRENT_SOURCE_DIR}/newtab
            $<TARGET_FILE_DIR:naomi-web>/newtab
    DEPENDS naomi-web)
