# 课题组仪器预约网站部署说明

这是一套可以上传到 GitHub Pages 的中文预约网站。GitHub Pages 负责显示网页，Supabase 负责登录、保存数据和检查预约规则。你可以用浏览器完成部署。

## 下载包里的文件

| 文件或文件夹 | 用在哪里 |
|---|---|
| `site/` | 把里面的网页文件和整个 `vendor/` 文件夹上传到 GitHub 仓库顶层 |
| `schema.sql` | 复制全部内容到 Supabase 的 SQL Editor，创建表和权限规则 |
| `admin-setup.sql` | 老师账号创建后，在 Supabase 的 SQL Editor 运行，授予网站管理员权限 |
| `README.md` | 本说明 |

## 第一步　创建 Supabase 项目

1. 登录 [Supabase Dashboard](https://supabase.com/dashboard)，点击 **New project**。选用 **Free**，项目名可填 `lab-booking`。给数据库设置一个强密码并妥善保存。
2. 等项目建好，左侧进入 **SQL Editor → New query**。用记事本打开 `schema.sql`，复制全部内容到编辑器，点击 **Run**。这个脚本用于新项目，成功后运行一次即可。如果出现红色报错，先记录完整报错，并确认连接的是刚创建的项目。
3. 点击项目顶部的 **Connect**，记下 **Project URL** 和 **Publishable key**。也可以在 **Settings → API Keys** 找公钥。形如 `sb_publishable_...` 的公钥可以放进网页，数据库通过登录状态和权限判断可以读取哪些记录。数据库密码、`sb_secret_...` 密钥、`service_role` 密钥和 SMTP 凭证只留在各自的管理后台。 [Supabase API keys](https://supabase.com/docs/guides/getting-started/api-keys)

在 Supabase 的项目创建页面，如有 **Enable Data API** 选项，保持开启。网站通过这个接口访问已设置权限的数据表。时区已经设为 `Asia/Shanghai`。若实验室位于其他时区，在第一次运行 `schema.sql` 前修改其中 `lab_timezone()` 返回的时区。 [Supabase Data API](https://supabase.com/docs/guides/api)

## 第二步　创建老师账号

1. 进入 Supabase **Authentication → Users**。
2. 点击 **Add user**，选择手动 **Create new user**，填老师的邮箱和密码，并确认该邮箱已被标记为已验证。若创建窗口有 **Auto Confirm User** 选项，可对你本人已经核实的邮箱勾选。老师账号无需填写学生资料。
3. 用记事本打开 `admin-setup.sql`。把 `teacher@example.com` 和 `老师姓名` 换成这个账号的实际邮箱和老师姓名。保留英文单引号。
4. 回到 **SQL Editor → New query**，复制改好的内容并点击 **Run**。如果有第二位老师，可创建第二个账号，再用其邮箱和姓名运行一次。老师日常只需登录预约网站即可管理仪器。

## 第三步　发布 GitHub Pages

1. 打开 `site/config.js`，只替换引号中的 **Project URL** 和 **Publishable key**。可把 `siteName` 改成课题组名称。保存时保留文件名 `config.js`。在 Windows 上记事本若要另存，文件类型选择“所有文件”并使用 UTF-8。
2. 在 GitHub 点击 **New repository**。仓库名可填 `lab-booking`，选择 **Public**，勾选添加 README 以创建默认分支。GitHub Free 的 Pages 支持公开仓库。 [GitHub Pages 发布设置](https://docs.github.com/en/pages/getting-started-with-github-pages/configuring-a-publishing-source-for-your-github-pages-site)
3. 在仓库的 **Code** 页选择 **Add file → Upload files**。打开解压后的 `site`，把里面的所有文件和整个 `vendor` 文件夹一起拖进去。上传页面应看到 `index.html`、`config.js`、`app.js`、`style.css` 和 `vendor/supabase.js` 等文件。保存到 `main` 分支。 [GitHub 网页上传说明](https://docs.github.com/en/repositories/working-with-files/managing-files/adding-a-file-to-a-repository)
4. 进入仓库 **Settings → Pages**。在 **Build and deployment** 下面选择 **Deploy from a branch → main → /(root) → Save**。等到 Pages 页面出现已发布地址，再用这个地址打开网站。
5. 网站地址通常形如 `https://你的GitHub用户名.github.io/lab-booking/`。GitHub 仓库只上传网页文件。真实的学生名单、电话号码和预约记录由网页写入 Supabase。

## 第四步　配置学生注册邮件

1. 回 Supabase 打开 **Authentication → URL Configuration**。把已发布的网站完整地址填到 **Site URL** 和 **Redirect URLs**，保留末尾的斜杠。确认注册链接和密码重置后都会回到这个站点。 [Supabase 跳转网址](https://supabase.com/docs/guides/auth/redirect-urls)
2. 确保已启用学生注册和 Email 登录。正式启用时检查 **Confirm email** 已打开。课程组网站里的预约授权由老师另外操作。邮箱验证只确认学生能收该邮箱的邮件，老师仍需核对学号与姓名。
3. 在 Supabase 的 **Authentication** 页面找到 **SMTP Settings**，打开自定义 SMTP，填写发信服务提供的主机、端口、用户名、密码和已配置的发件地址。优先问学校是否提供允许应用使用的 SMTP。也可以选择有免费额度的服务，例如 Brevo，并按发信商要求验证发件人或域名。默认 Supabase 发信服务只发给项目团队成员，常规学生注册和密码重置需要自定义 SMTP。 [Supabase 自定义 SMTP](https://supabase.com/docs/guides/auth/auth-smtp) · [Brevo 免费额度](https://help.brevo.com/hc/en-us/articles/208580669-FAQs-What-are-the-limits-of-the-Free-plan)
4. 如果暂时没有 SMTP，在只用虚拟资料的试验项目中，可临时关闭 **Confirm email** 测试注册和预约。关闭时输入的邮箱没有经过验证，普通学生也无法使用默认服务重置密码。正式使用前重新开启确认并用真实可收信的测试邮箱验证注册和找回密码。试验账号使用测试项目，或在切换前清理。

## 第五步　先用测试数据验收

用一个普通窗口登录老师账号，再用两个独立浏览器或浏览器配置文件分别登录测试学生 A 和 B。多个同一浏览器的隐私窗口有可能共享同一次登录，建议用独立的浏览器配置文件。

| 操作 | 应该看到什么 |
|---|---|
| 老师录入一台测试仪器，状态选“可预约” | 学生登录后能看见仪器，并可以查询占用时间 |
| 学生 A 刚完成注册 | 可查看仪器，尚未获得预约权限 |
| 老师在“学生与权限”给学生 A 开通指定仪器 | A 刷新后可预约该仪器，其他仪器仍需要老师授权 |
| 老师给 B 也开通同一台仪器，A 和 B 同时尝试预约重叠时段 | 只有一条预约成功。前一条结束时间等于后一条开始时间时，两条都可保存 |
| A 在“我的预约”改期或取消 | A 只能操作自己尚未开始的预约。B 只看见占用时间 |
| 老师在“预约管理”改期或取消学生预约 | 改约也要符合该学生的仪器权限、仪器状态和时间冲突规则 |
| 老师将仪器状态改为“维护中”或“停用” | 禁止新预约和改约至该仪器。已有预约可由老师查看及取消 |
| 老师点击“删除仪器” | 仪器从目录下架，未来预约自动取消，历史记录保留 |
| 老师点击“删除学生” | 学生账号和注册资料删除，未来预约自动取消，历史预约去掉账号关联后保留。原登录会话失去网站数据访问权限 |

试用时，如果老师首次打开网站显示“账号暂无网站访问权限”，回到第二步确认已为正确邮箱执行老师授权。学生点完注册链接回到错误地址时，检查第四步的两个网址。需要核查 GitHub 发布时，去仓库 **Settings → Pages** 查看是否已经发布，以及 `index.html` 是否在仓库顶层。

## 日常操作规则

- 学生注册必填学号、姓名、隶属小组、主导师和联系电话。副导师与职称选填，职称提供博士、硕士、博后、科研助理、本科生五项。邮箱和密码用于登录。
- 仪器录入必填名称、规格型号、存放地点、管理员、联系电话和当前状态。隶属小组与备注选填。
- 老师撤销某台仪器的预约权限后，学生无法新约或改约至该仪器。已经保存的预约可由老师按需要单独取消。
- 登录后的仪器目录显示仪器联系人和联系电话，建议填写实验室对外联系号码。学生的学号和电话仅其本人及老师可通过数据库权限读取。占用查询只返回时间。
- Supabase Free 项目在一段时间活动量低时可能暂停，尤其是假期。返校前可以打开 Dashboard，查看项目状态并按需恢复。若组员主要使用校园网，先在所在校区实测网站、注册邮件和预约保存，再开始收集真实资料。 [Supabase 免费项目暂停规则](https://supabase.com/docs/guides/platform/free-project-pausing)
