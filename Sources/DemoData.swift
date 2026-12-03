import Foundation

enum DemoData {
    static var snapshot: DashboardSnapshot {
        let now = Date()
        return DashboardSnapshot(
            schemaVersion: 1,
            snapshotVersion: Int64(now.timeIntervalSince1970 * 1_000),
            account: AccountSummary(name: "Alex", email: "alex@runteams.ai", plan: "Pro"),
            host: HostStatus(
                name: "Alex 的 MacBook Pro",
                platform: "macOS",
                isOnline: true,
                lastSeenAt: now.addingTimeInterval(-8),
                version: "0.1.0"
            ),
            interventions: [
                Intervention(
                    id: "workflow:44",
                    workflowId: 44,
                    pipelineId: 1,
                    targetType: "workflow",
                    kind: "information",
                    title: "员工需要你的回复",
                    reason: "这份方案应该优先面向独立开发者，还是企业团队？",
                    context: "两类用户的采购路径不同，员工需要你明确本轮方案的主要对象。",
                    recovery: "回复后会从当前岗位继续运行。",
                    pipelineName: "产品立项评审",
                    positionName: "提审",
                    taskTitle: "远程管理 AI 智能体团队",
                    attemptCount: 1,
                    artifactCount: 3,
                    createdAt: now.addingTimeInterval(-420),
                    actions: [
                        InterventionAction(id: "respond", label: "回复并继续", style: "primary"),
                        InterventionAction(id: "terminate", label: "终止任务", style: "danger")
                    ]
                ),
                Intervention(
                    id: "workflow:45",
                    workflowId: 45,
                    pipelineId: 1,
                    targetType: "workflow",
                    kind: "blocked",
                    title: "任务已阻塞",
                    reason: "验收规则要求至少两个独立来源，目前只有一个。",
                    context: "已有竞品资料完整，但缺少一条目标用户原话。",
                    recovery: "补充信息或直接重试后，将从“竞品深拆”岗位恢复。",
                    pipelineName: "产品立项评审",
                    positionName: "竞品深拆",
                    taskTitle: "AI 团队模板市场",
                    attemptCount: 2,
                    artifactCount: 1,
                    createdAt: now.addingTimeInterval(-1_860),
                    actions: [
                        InterventionAction(id: "retry", label: "立即重试", style: "primary"),
                        InterventionAction(id: "terminate", label: "终止任务", style: "danger")
                    ]
                )
            ],
            workflows: [
                WorkflowSummary(
                    id: "run-market-01",
                    taskTitle: "竞品定价更新",
                    pipelineName: "每周竞品情报",
                    employeeName: "竞品分析师",
                    positionName: "价格核查",
                    status: "running",
                    progress: 0.64,
                    recentUpdate: "已核对 9 个产品，正在整理套餐差异",
                    startedAt: now.addingTimeInterval(-1_120),
                    finishedAt: nil,
                    artifactCount: 2,
                    events: [
                        WorkflowEvent(id: "e1", title: "开始价格核查", detail: "加载本周竞品清单", timestamp: now.addingTimeInterval(-1_120), kind: "system"),
                        WorkflowEvent(id: "e2", title: "完成第一轮采集", detail: "已核对 9 个产品", timestamp: now.addingTimeInterval(-320), kind: "progress"),
                        WorkflowEvent(id: "e3", title: "正在整理套餐差异", detail: "预计下一步进入独立验收", timestamp: now.addingTimeInterval(-42), kind: "progress")
                    ]
                ),
                WorkflowSummary(
                    id: "run-docs-02",
                    taskTitle: "新手引导文档",
                    pipelineName: "内容生产",
                    employeeName: "技术写作者",
                    positionName: "等待重试",
                    status: "retry_wait",
                    progress: 0.38,
                    recentUpdate: "网络连接中断，3 分钟后自动重试",
                    startedAt: now.addingTimeInterval(-2_740),
                    finishedAt: nil,
                    artifactCount: 0,
                    events: [
                        WorkflowEvent(id: "e4", title: "初稿完成", detail: "进入事实核对", timestamp: now.addingTimeInterval(-1_100), kind: "progress"),
                        WorkflowEvent(id: "e5", title: "等待自动重试", detail: "网络连接中断", timestamp: now.addingTimeInterval(-130), kind: "warning")
                    ]
                ),
                WorkflowSummary(
                    id: "run-release-03",
                    taskTitle: "0.1.0 发布检查",
                    pipelineName: "软件交付",
                    employeeName: "发布经理",
                    positionName: "已交付",
                    status: "succeeded",
                    progress: 1,
                    recentUpdate: "构建、测试和发布说明均已完成",
                    startedAt: now.addingTimeInterval(-18_600),
                    finishedAt: now.addingTimeInterval(-12_200),
                    artifactCount: 5,
                    events: []
                )
            ],
            pipelines: pipelineBoards(now: now),
            activity: [
                ActivitySummary(id: "a1", title: "发布检查已完成", detail: "5 个交付文件已保存", pipelineName: "软件交付", timestamp: now.addingTimeInterval(-12_200), kind: "success"),
                ActivitySummary(id: "a2", title: "竞品情报进入价格核查", detail: "竞品分析师正在运行", pipelineName: "每周竞品情报", timestamp: now.addingTimeInterval(-1_120), kind: "running"),
                ActivitySummary(id: "a3", title: "新手引导等待重试", detail: "网络连接中断", pipelineName: "内容生产", timestamp: now.addingTimeInterval(-130), kind: "warning")
            ],
            syncedAt: now
        )
    }

    private static func pipelineBoards(now: Date) -> [PipelineBoard] {
        [
            PipelineBoard(
                id: "product-review",
                name: "产品立项评审",
                revision: "v12",
                access: .readOnly,
                positions: [
                    PipelinePosition(
                        id: "research",
                        name: "需求分析",
                        employeeName: "需求分析师",
                        summary: "验证需求强度与成立条件",
                        tasks: [
                            WorkflowTask(
                                id: "workflow-remote-pipeline",
                                title: "远程管理 AI 智能体团队",
                                summary: "验证移动端远程查看与介入的产品价值",
                                status: "succeeded",
                                progress: 1,
                                updatedAt: now.addingTimeInterval(-4_200),
                                artifactCount: 3,
                                documents: [
                                    TaskDocument(id: "artifact:9001", name: "移动端立项备忘录.md", kind: "文档", readable: true, size: 8_420, positionName: "需求分析", employeeName: "需求分析师", revision: 2, revisedByHuman: true, createdAt: now.addingTimeInterval(-4_200)),
                                    TaskDocument(id: "artifact:9002", name: "用户场景拆解.md", kind: "文档", readable: true, size: 3_180, positionName: "需求分析", employeeName: "需求分析师", createdAt: now.addingTimeInterval(-7_800)),
                                    TaskDocument(id: "artifact:9003", name: "场景优先级.csv", kind: "表格", readable: true, size: 640, positionName: "需求分析", employeeName: "需求分析师", createdAt: now.addingTimeInterval(-7_500))
                                ],
                                records: [
                                    EmployeeWorkRecord(id: "wr-1", positionName: "需求分析", employeeName: "需求分析师", title: "完成用户场景拆解", detail: "确认高频场景集中在离开电脑后的状态检查、异常处理和审批。", timestamp: now.addingTimeInterval(-7_800), kind: "progress", artifactCount: 1),
                                    EmployeeWorkRecord(id: "wr-2", positionName: "需求分析", employeeName: "需求分析师", title: "提交立项备忘录", detail: "结论为移动能力 GO，先以只读监控和有限控制验证留存。", timestamp: now.addingTimeInterval(-4_200), kind: "delivery", artifactCount: 2)
                                ]
                            ),
                            WorkflowTask(
                                id: "workflow-template-market",
                                title: "AI 团队模板市场",
                                summary: "评估模板发现、复制和分发需求",
                                status: "waiting",
                                progress: 0.42,
                                updatedAt: now.addingTimeInterval(-1_860),
                                artifactCount: 1,
                                documents: [
                                    TaskDocument(id: "artifact:9004", name: "模板市场竞品样本.md", kind: "文档", readable: true, size: 5_260, positionName: "需求分析", employeeName: "需求分析师", createdAt: now.addingTimeInterval(-3_500))
                                ],
                                records: [
                                    EmployeeWorkRecord(id: "wr-3", positionName: "需求分析", employeeName: "需求分析师", title: "完成竞品样本收集", detail: "已覆盖 8 个 Agent 工作流与自动化模板产品。", timestamp: now.addingTimeInterval(-3_500), kind: "progress", artifactCount: 1),
                                    EmployeeWorkRecord(id: "wr-4", positionName: "需求分析", employeeName: "验收员", title: "请求补充证据", detail: "目前只有一个独立用户来源，需要补充目标用户原话。", timestamp: now.addingTimeInterval(-1_860), kind: "warning", artifactCount: 0)
                                ]
                            )
                        ]
                    ),
                    PipelinePosition(
                        id: "proposal",
                        name: "产品方案",
                        employeeName: "产品经理",
                        summary: "定义范围、交互与成功指标",
                        tasks: [
                            WorkflowTask(
                                id: "workflow-mobile-board",
                                title: "移动端多列看板",
                                summary: "保留网页端智能体团队结构，适配横竖屏浏览",
                                status: "running",
                                progress: 0.68,
                                updatedAt: now.addingTimeInterval(-48),
                                artifactCount: 2,
                                records: [
                                    EmployeeWorkRecord(id: "wr-5", positionName: "产品方案", employeeName: "产品经理", title: "确定移动信息架构", detail: "iPhone 与 iPad 均使用岗位多列看板，不转换为纵向时间线。", timestamp: now.addingTimeInterval(-520), kind: "decision", artifactCount: 1),
                                    EmployeeWorkRecord(id: "wr-6", positionName: "产品方案", employeeName: "产品经理", title: "细化只读边界", detail: "允许浏览岗位、卡片、记录与产物摘要；禁止新增、拖拽和编辑。", timestamp: now.addingTimeInterval(-48), kind: "progress", artifactCount: 1)
                                ]
                            )
                        ]
                    ),
                    PipelinePosition(
                        id: "design",
                        name: "交互设计",
                        employeeName: "产品设计师",
                        summary: "形成可实现的跨设备体验",
                        tasks: [
                            WorkflowTask(
                                id: "workflow-ipad-layout",
                                title: "iPad 横屏监控台",
                                summary: "验证分栏导航与多列看板同时出现",
                                status: "queued",
                                progress: nil,
                                updatedAt: now.addingTimeInterval(-900),
                                artifactCount: 0,
                                records: [
                                    EmployeeWorkRecord(id: "wr-7", positionName: "交互设计", employeeName: "调度器", title: "任务已派发", detail: "等待产品设计师开始处理。", timestamp: now.addingTimeInterval(-900), kind: "system", artifactCount: 0)
                                ]
                            )
                        ]
                    ),
                    PipelinePosition(
                        id: "engineering",
                        name: "工程开发",
                        employeeName: "iOS 工程师",
                        summary: "实现 SwiftUI 移动客户端",
                        tasks: []
                    ),
                    PipelinePosition(
                        id: "acceptance",
                        name: "验收发布",
                        employeeName: "发布经理",
                        summary: "测试、签名与分发",
                        tasks: []
                    )
                ]
            ),
            PipelineBoard(
                id: "weekly-intelligence",
                name: "每周竞品情报",
                revision: "v7",
                access: .readOnly,
                positions: [
                    PipelinePosition(id: "collect", name: "信息采集", employeeName: "研究员", summary: "采集本周公开变化", tasks: []),
                    PipelinePosition(
                        id: "pricing",
                        name: "价格核查",
                        employeeName: "竞品分析师",
                        summary: "核对套餐、额度与限制",
                        tasks: [
                            WorkflowTask(
                                id: "workflow-pricing-update",
                                title: "竞品定价更新",
                                summary: "核对 9 个产品的最新套餐差异",
                                status: "running",
                                progress: 0.64,
                                updatedAt: now.addingTimeInterval(-42),
                                artifactCount: 2,
                                records: [
                                    EmployeeWorkRecord(id: "wr-8", positionName: "信息采集", employeeName: "研究员", title: "完成第一轮采集", detail: "已保存 9 个产品的公开价格页快照。", timestamp: now.addingTimeInterval(-1_120), kind: "delivery", artifactCount: 2),
                                    EmployeeWorkRecord(id: "wr-9", positionName: "价格核查", employeeName: "竞品分析师", title: "整理套餐差异", detail: "正在统一月付、年付和用量限制的比较口径。", timestamp: now.addingTimeInterval(-42), kind: "progress", artifactCount: 0)
                                ]
                            )
                        ]
                    ),
                    PipelinePosition(id: "verify", name: "独立验收", employeeName: "事实核查员", summary: "复核来源与关键数字", tasks: []),
                    PipelinePosition(id: "publish", name: "发布归档", employeeName: "情报编辑", summary: "生成摘要并保存产物", tasks: [])
                ]
            )
        ]
    }
}

extension DemoData {
    static let documentNames: [String: String] = [
        "artifact:9001": "移动端立项备忘录.md",
        "artifact:9002": "用户场景拆解.md",
        "artifact:9003": "场景优先级.csv",
        "artifact:9004": "模板市场竞品样本.md"
    ]

    static let documentBodies: [String: String] = [
        "artifact:9001": """
        # 移动端立项备忘录

        **结论：GO（先做只读监控 + 有限控制）**

        ## 一、要解决什么
        智能体团队 24 小时在跑，人不可能一直守在电脑前。离开电脑后需要知道：卡在哪、要不要我拍板。

        ## 二、范围
        | 能力 | 首版 | 理由 |
        |---|---|---|
        | 状态查看 | 是 | 最高频 |
        | 审批与终止 | 是 | 闸的核心动作 |
        | 编辑配置 | 否 | 手机上误操作代价高 |

        ## 三、风险
        1. 同步载荷里不能带凭据和工作区路径。
        2. 审批要能读到被审的内容，否则等于盲签。
        """,
        "artifact:9002": """
        # 用户场景拆解

        ## 高频场景
        - 通勤路上确认夜里那批任务有没有卡住
        - 收到"需要人工"通知后，读完产出再拍板
        - 发现跑错了，直接终止

        ## 低频场景
        - 改智能体团队配置（明确不做）
        """,
        "artifact:9003": "场景,频次,首版是否覆盖\n状态查看,高,是\n审批拍板,高,是\n终止运行,中,是\n改配置,低,否\n",
        "artifact:9004": """
        # 模板市场竞品样本

        覆盖 8 个 Agent 工作流与自动化模板产品。

        ## 待补
        目前只有一个独立用户来源，需要补充目标用户原话。
        """
    ]
}
