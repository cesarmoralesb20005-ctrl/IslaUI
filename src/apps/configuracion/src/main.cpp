#include <QApplication>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QStandardPaths>
#include <QTimer>

#include "backend.h"
#include "iconprovider.h"

int main(int argc, char *argv[])
{
    // Fondo con canal alfa para que KWin pueda desenfocar lo que hay detrás.
    QQuickWindow::setDefaultAlphaBuffer(true);
    QApplication app(argc, argv);
    if (app.devicePixelRatio() <= 1.05)
        QQuickWindow::setTextRenderType(QQuickWindow::NativeTextRendering);
    app.setApplicationName(QStringLiteral("cristal-settings"));
    app.setApplicationDisplayName(QStringLiteral("Configuración de Isla"));
    app.setDesktopFileName(QStringLiteral("io.github.cristal.settings"));
    // Fuera de Plasma (o sin el tema de plataforma de KDE) asegurar Brisa.
    QStringList iconPaths = QIcon::themeSearchPaths();
    for (const QString &p : QStandardPaths::locateAll(QStandardPaths::GenericDataLocation, QStringLiteral("icons"),
                                                      QStandardPaths::LocateDirectory))
        if (!iconPaths.contains(p))
            iconPaths << p;
    QIcon::setThemeSearchPaths(iconPaths);
    QIcon::setFallbackThemeName(QStringLiteral("breeze"));
    if (QIcon::themeName().isEmpty() || QIcon::themeName() == QLatin1String("hicolor"))
        QIcon::setThemeName(QStringLiteral("breeze"));
    app.setWindowIcon(QIcon::fromTheme(QStringLiteral("islaui-configuracion"),
                                       QIcon(QStringLiteral(":/islaui-configuracion.svg"))));

    // Controles propios dibujados en QML sobre el estilo Basic (personalizable).
    QQuickStyle::setStyle(QStringLiteral("Basic"));

    Backend backend;
    qmlRegisterSingletonInstance("CristalBackend", 1, 0, "Backend", &backend);

    QQmlApplicationEngine engine;
    engine.addImportPath(QStringLiteral("qrc:/"));
    engine.addImportPath(QStringLiteral("qrc:/qt/qml"));
    engine.addImageProvider(QStringLiteral("icon"), new IconProvider);

    QString start = QStringLiteral("temas");
    if (app.arguments().size() > 1)
        start = app.arguments().at(1);
    engine.rootContext()->setContextProperty(QStringLiteral("startPage"), start);

    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app,
                     [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
#if QT_VERSION >= QT_VERSION_CHECK(6, 5, 0)
    engine.loadFromModule("Cristal", "Main");
#else
    engine.load(QUrl(QStringLiteral("qrc:/Cristal/qml/Main.qml")));
#endif

    // Modo de captura para pruebas: CRISTAL_SHOT=/ruta.png guarda la ventana y sale.
    const QString shot = qEnvironmentVariable("CRISTAL_SHOT");
    if (!shot.isEmpty()) {
        QTimer::singleShot(2500, &app, [&engine, shot] {
            if (auto *w = qobject_cast<QQuickWindow *>(engine.rootObjects().value(0)))
                w->grabWindow().save(shot);
            QCoreApplication::quit();
        });
    }
    return app.exec();
}
