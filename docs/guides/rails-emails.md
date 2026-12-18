# Charts in emails

Most email clients block JavaScript and SVG, and Gmail blocks `data:` images. The
reliable approach is an inline-attached PNG. rbplot also attaches a dark-mode variant for
clients that honour `prefers-color-scheme` (Apple Mail, Outlook on macOS and iOS).

```ruby
class ReportMailer < ApplicationMailer
  include Rbplot::Rails::Mailer

  def weekly(user)
    fig, ax = Rbplot.subplots(figsize: [6, 3])
    ax.title = "Signups this week"
    ax.bar(%w[Mon Tue Wed Thu Fri Sat Sun], user.signups_by_weekday, show_values: true)

    attach_rbplot(fig, name: "signups", dark: true)   # signups.png + signups-dark.png, 2x resolution
    mail(to: user.email, subject: "Your weekly report")
  end
end
```

```erb
<%# app/views/report_mailer/weekly.html.erb %>
<%= rbplot_mail_picture("signups", alt: "Signups by weekday", width: 600) %>
```

`rbplot_mail_picture` renders a `<picture>` element whose `<source>` switches to the dark
PNG under `prefers-color-scheme: dark`; other clients show the light image. Alt text is
required: many clients block images until the reader allows them.

To use your brand colours in light and dark:

```ruby
light = Rbplot::Theme.from_brand("#c2410c", name: :acme)
Rbplot::Theme.from_brand("#c2410c", dark: true, name: :acme_dark)
attach_rbplot(fig.with_theme(:acme), name: "signups", dark: :acme_dark)
```
