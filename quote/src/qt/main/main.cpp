#include <QCoreApplication>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QDebug>
#include <cstdio>

#include "pricepair.h"

// 命令行自检：直接驱动 C++ 业务内核，验证 SQLite 闭环（不依赖界面点击）
static int selfTest(int argc, char *argv[])
{
    QCoreApplication app(argc, argv);
    PricePair w;
    auto step = [&](const char *name, bool ok) {
        std::fprintf(stderr, "%s %s %s\n", ok ? "[PASS]" : "[FAIL]", name,
                     ok ? "" : qPrintable(w.lastError()));
        std::fflush(stderr);
        return ok;
    };
    bool ok = true;
    ok &= step("initialize / SQLite 建库与种子", w.initialize());
    ok &= step("resetCase / 恢复样例初始状态", w.resetCase());
    ok &= step("analyze / 三路召回 + 硬过滤 + 打分", w.analyze());
    std::fprintf(stderr, "       候选数:%d trace:%s\n", w.candidates().size(), qPrintable(w.traceId()));
    ok &= step("confirmField 宽度", w.confirmField(5, "1000"));
    ok &= step("confirmField 长度", w.confirmField(6, "2000"));
    ok &= step("createDraft 供应商基准", w.createDraft("supplier", 2.0, 1.0));
    std::fprintf(stderr, "       草稿数:%d 步骤数:%d\n", w.drafts().size(), w.steps().size());
    ok &= step("applyOverride 运费 2.50", w.applyOverride(2.50, "price_changed"));
    ok &= step("submitDraft 提交审核", w.submitDraft());
    ok &= step("approveDraft 审核通过", w.approveDraft(true, "价格与依据核对无误"));
    const QString preview = w.exportDraft();
    ok &= step("exportDraft 导出预览", preview.contains("总价"));
    ok &= step("importRows 导入两行（含错误行）", w.importRows(
        "[{\"supplier_id\":21,\"material\":\"铜\",\"price\":\"197.00\",\"unit_code\":\"张\"},"
        "{\"supplier_id\":21,\"material\":\"铜\",\"price\":\"bad\",\"unit_code\":\"张\"}]",
        "supplier_quote"));
    ok &= step("backup 数据库备份", w.backup());
    std::fprintf(stderr, "       %s\n", qPrintable(w.dbStats()));
    return ok ? 0 : 1;
}

int main(int argc, char *argv[])
{
    const bool selfTestMode = argc > 1 && QLatin1String(argv[1]) == QLatin1String("--selftest");
    if (selfTestMode)
        return selfTest(argc, argv);
    if (argc > 1 && QLatin1String(argv[1]) == QLatin1String("--reset")) {
        QCoreApplication app(argc, argv);
        PricePair w;
        w.initialize();
        w.resetCase();
        return 0;
    }

    QGuiApplication app(argc, argv);
    app.setOrganizationName("pq");
    app.setApplicationName("智询问价");

    PricePair workbench;
    if (!workbench.initialize())
        qWarning() << "初始化失败:" << workbench.lastError();

    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty("workbench", &workbench);
    QObject::connect(
        &engine,
        &QQmlApplicationEngine::objectCreationFailed,
        &app,
        []() { QCoreApplication::exit(-1); },
        Qt::QueuedConnection);
    engine.loadFromModule("quote", "Main");

    return QGuiApplication::exec();
}
