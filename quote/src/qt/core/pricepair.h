#pragma once

#include <QObject>
#include <QString>
#include <QVariantList>
#include <QSqlDatabase>

// 智询问价业务内核：SQLite 持久化 + 检索/计价/状态机/审计。
// QML 只绑定这里的属性与 Q_INVOKABLE，不写业务判断。
class PricePair : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QString traceId READ traceId NOTIFY caseChanged)
    Q_PROPERTY(QString inquiryId READ inquiryId NOTIFY caseChanged)
    Q_PROPERTY(QString customer READ customer NOTIFY caseChanged)
    Q_PROPERTY(QString message READ message NOTIFY caseChanged)
    Q_PROPERTY(QString status READ status NOTIFY caseChanged)
    Q_PROPERTY(QString dataSource READ dataSource CONSTANT)
    Q_PROPERTY(QString modelNote READ modelNote NOTIFY caseChanged)
    Q_PROPERTY(QString lastError READ lastError NOTIFY caseChanged)
    Q_PROPERTY(QString dbStats READ dbStats NOTIFY caseChanged)

    Q_PROPERTY(QVariantList fields READ fields NOTIFY caseChanged)
    Q_PROPERTY(QVariantList candidates READ candidates NOTIFY caseChanged)
    Q_PROPERTY(QVariantList evidence READ evidence NOTIFY caseChanged)
    Q_PROPERTY(QVariantList tasks READ tasks NOTIFY caseChanged)
    Q_PROPERTY(QVariantList snapshots READ snapshots NOTIFY caseChanged)
    Q_PROPERTY(QVariantList audit READ audit NOTIFY caseChanged)
    Q_PROPERTY(QVariantList rules READ rules NOTIFY caseChanged)
    Q_PROPERTY(QVariantList drafts READ drafts NOTIFY caseChanged)
    Q_PROPERTY(QVariantList steps READ steps NOTIFY caseChanged)

    Q_PROPERTY(qreal materialUnit READ materialUnit NOTIFY caseChanged)
    Q_PROPERTY(qreal weightPerSheet READ weightPerSheet NOTIFY caseChanged)
    Q_PROPERTY(qreal supplierPrice READ supplierPrice NOTIFY caseChanged)
    Q_PROPERTY(qreal freightDefault READ freightDefault NOTIFY caseChanged)
    Q_PROPERTY(qreal packaging READ packaging NOTIFY caseChanged)
    Q_PROPERTY(qreal markupRate READ markupRate NOTIFY caseChanged)
    Q_PROPERTY(int quantity READ quantity NOTIFY caseChanged)

public:
    explicit PricePair(QObject *parent = nullptr);
    ~PricePair() override;

    QString traceId() const { return m_traceId; }
    QString inquiryId() const { return m_inquiryId; }
    QString customer() const { return m_customer; }
    QString message() const { return m_message; }
    QString status() const { return m_status; }
    QString dataSource() const { return QStringLiteral("合成数据 · SQLite 真实存储 · 非企业实测"); }
    QString modelNote() const { return m_modelNote; }
    QString lastError() const { return m_lastError; }
    QString dbStats() const;

    QVariantList fields() const { return m_fields; }
    QVariantList candidates() const { return m_candidates; }
    QVariantList evidence() const { return m_evidence; }
    QVariantList tasks() const { return m_tasks; }
    QVariantList snapshots() const { return m_snapshots; }
    QVariantList audit() const { return m_audit; }
    QVariantList rules() const { return m_rules; }
    QVariantList drafts() const { return m_drafts; }
    QVariantList steps() const { return m_steps; }

    qreal materialUnit() const { return m_materialUnit; }
    qreal weightPerSheet() const { return m_weightPerSheet; }
    qreal supplierPrice() const { return m_supplierPrice; }
    qreal freightDefault() const { return m_freightDefault; }
    qreal packaging() const { return m_packaging; }
    qreal markupRate() const { return m_markupRate; }
    int quantity() const { return m_quantity; }

signals:
    void caseChanged();
    void actionFinished(const QString &action, bool ok);

public slots:
    // 启动：建库、迁移、种子、装载样例
    bool initialize();
    bool resetCase();                     // 自检用：把样例恢复到初始状态
    // 业务动作
    bool analyze();                       // 三路召回 + 硬过滤 + 打分 + 证据
    bool confirmField(int fieldId, const QString &value);
    bool createDraft(const QString &basis, double freight, double packaging);
    bool applyOverride(double value, const QString &reason);
    bool submitDraft();
    bool approveDraft(bool approve, const QString &comment);
    bool importRows(const QString &jsonRows, const QString &entityType);
    bool backup();
    QString exportDraft();
    void selectTask(int id);

private:
    bool openDatabase();
    bool createSchema();
    bool seedIfEmpty();
    void rebuildFts();
    void loadCase();
    void loadLists();
    void setError(const QString &message);
    void writeAudit(const QString &action, const QString &objectType, int objectId,
                    const QString &before = QString(), const QString &after = QString());

    qint64 parseMoney(const QString &text, bool *ok = nullptr) const;
    QString moneyString(qint64 minor) const;
    int rateBps(const QString &text) const;
    bool canTransition(const QString &from, const QString &to);

    QSqlDatabase m_db;
    QString m_traceId, m_inquiryId, m_customer, m_message, m_status, m_modelNote, m_lastError;
    QVariantList m_fields, m_candidates, m_evidence, m_tasks, m_snapshots, m_audit, m_rules, m_drafts, m_steps;
    qreal m_materialUnit = 65.0;
    qreal m_weightPerSheet = 3.0;
    qreal m_supplierPrice = 198.0;
    qreal m_freightDefault = 2.0;
    qreal m_packaging = 1.0;
    qreal m_markupRate = 0.10;
    int m_quantity = 200;
    int m_inquiry = 1001;
    int m_draftId = 0;
};
